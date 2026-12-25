#!/usr/bin/env python3
"""JSON bridge between Omarchy's io.github.zfrench661.cliamp popup and cliamp v3 IPC."""

import json
import os
import re
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
CLIAMP_OPEN = os.path.join(HOME, ".local", "bin", "cliamp-open")
CLIAMP_BIN = os.path.join(HOME, ".local", "bin", "cliamp")
if not os.path.isfile(CLIAMP_BIN):
    CLIAMP_BIN = "cliamp"
SOCK_PATH = os.path.join(HOME, ".config", "cliamp", "cliamp.sock")
CACHE_DIR = os.path.join(HOME, ".cache", "omarchy", "cliamp-popup")

VALID_PROVIDERS = {"local", "navidrome", "spotify", "cliamp", "ytmusic", "radio", "podcast"}
CACHE_TTL = {
    "local": 0,
    "navidrome": 60,
    "spotify": 120,
    "cliamp": 300,
    "ytmusic": 180,
}
MAX_ITEMS = 500


def clean(text, limit=110):
    s = re.sub(r"[\x00-\x1f\x7f]", " ", str(text or ""))
    return re.sub(r"\s+", " ", s).strip()[:limit]


def fmt_dur(secs):
    try:
        n = int(float(secs or 0))
    except (ValueError, TypeError):
        return ""
    if n <= 0:
        return ""
    h, rem = divmod(n, 3600)
    m, s = divmod(rem, 60)
    if h > 0:
        return f"{h}:{m:02d}:{s:02d}"
    return f"{m}:{s:02d}"


def run_cliamp(args, timeout=12):
    proc = subprocess.run(
        [CLIAMP_BIN] + args,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout,
    )
    out = (proc.stdout or "").strip()
    if proc.returncode != 0:
        err = clean((proc.stderr or out or "cliamp command failed"), 180)
        raise RuntimeError(err)
    return json.loads(out) if out else {}


def ensure_running():
    if os.path.exists(SOCK_PATH):
        try:
            run_cliamp(["remote", "state"], timeout=2)
            return
        except Exception:
            pass
    if os.path.isfile(CLIAMP_OPEN):
        subprocess.run([CLIAMP_OPEN, "ensure"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=8)


def remote_call(method, params=None, timeout=15):
    args = ["remote", "call"]
    if params is not None:
        args += ["--params", json.dumps(params)]
    args.append(method)
    return run_cliamp(args, timeout=timeout)


def normalize_tracks(raw_tracks):
    out = []
    for i, t in enumerate((raw_tracks or [])[:MAX_ITEMS]):
        if not isinstance(t, dict):
            continue
        idx = t.get("index")
        if idx is None:
            idx = i
        title = clean(t.get("title") or t.get("name") or os.path.basename(str(t.get("path") or "")), 100)
        artist = clean(t.get("artist") or t.get("album") or "", 70)
        out.append({
            "index": int(idx),
            "title": title or f"Track {int(idx) + 1}",
            "artist": artist,
            "duration": fmt_dur(t.get("duration") or t.get("duration_secs")),
        })
    return out


def normalize_albums(raw_albums, provider):
    out = []
    for a in (raw_albums or [])[:MAX_ITEMS]:
        if not isinstance(a, dict):
            continue
        aid = str(a.get("id") or "")
        name = clean(a.get("name") or a.get("title") or aid, 95)
        if not aid or not name:
            continue
        year = a.get("year")
        count = a.get("track_count")
        out.append({
            "id": aid[:200],
            "name": name,
            "artist": clean(a.get("artist") or "", 70),
            "year": int(year) if isinstance(year, (int, float)) and year > 0 else 0,
            "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
            "provider": provider,
        })
    return out


def build_snapshot():
    ensure_running()
    snap = run_cliamp(["remote", "state"], timeout=4)
    q_res = remote_call("queue.list", {"limit": 200}, timeout=5)
    queue = normalize_tracks(q_res.get("items") or q_res.get("tracks"))

    player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
    q_meta = snap.get("queue") if isinstance(snap.get("queue"), dict) else {}
    track_obj = snap.get("track") if isinstance(snap.get("track"), dict) else {}

    idx = q_meta.get("index")
    if idx is None:
        idx = q_res.get("index", -1)
    idx = int(idx)

    title = clean(track_obj.get("title") or "", 100)
    artist = clean(track_obj.get("artist") or "", 70)
    if not title and 0 <= idx < len(queue):
        title = queue[idx]["title"]
        artist = queue[idx]["artist"]

    return {
        "ok": True,
        "state": clean(player.get("state") or "stopped", 20).lower(),
        "title": title,
        "artist": artist,
        "index": idx,
        "shuffle": bool(q_meta.get("shuffle", False)),
        "repeat": clean(q_meta.get("repeat") or "off", 16).capitalize(),
        "position": int(float(player.get("position") or 0)),
        "duration": int(float(player.get("duration") or track_obj.get("duration") or 0)),
        "queue": queue,
    }


def load_cache(name, ttl, refresh=False):
    if refresh or ttl <= 0:
        return None
    cpath = os.path.join(CACHE_DIR, f"{name}.json")
    if os.path.isfile(cpath):
        try:
            if time.time() - os.path.getmtime(cpath) < ttl:
                with open(cpath, "r", encoding="utf-8") as fh:
                    cached = json.load(fh)
                if isinstance(cached, dict) and cached.get("ok"):
                    return cached
        except (OSError, ValueError):
            pass
    return None


def save_cache(name, ttl, payload):
    if ttl <= 0:
        return
    try:
        os.makedirs(CACHE_DIR, mode=0o700, exist_ok=True)
        cpath = os.path.join(CACHE_DIR, f"{name}.json")
        tmp = cpath + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(payload, fh)
        os.replace(tmp, cpath)
    except OSError:
        pass


def fetch_playlists(provider, refresh=False):
    if provider not in VALID_PROVIDERS:
        raise RuntimeError(f"Unsupported provider: {provider}")
    ttl = CACHE_TTL.get(provider, 60)
    cached = load_cache(f"playlists-{provider}", ttl, refresh)
    if cached is not None:
        return cached

    ensure_running()
    res = remote_call("provider.playlists", {"provider": provider, "limit": 200}, timeout=15)
    raw = res.get("items") or res.get("playlists") or []
    items = []
    for p in raw[:200]:
        if not isinstance(p, dict):
            continue
        pid = str(p.get("id") or p.get("name") or "")
        name = clean(p.get("name") or pid, 90)
        if not pid or not name:
            continue
        count = p.get("track_count")
        items.append({
            "id": pid[:200],
            "name": name,
            "provider": provider,
            "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
        })
    payload = {"ok": True, "provider": provider, "playlists": items}
    save_cache(f"playlists-{provider}", ttl, payload)
    return payload


def fetch_artists(provider, refresh=False):
    if provider not in VALID_PROVIDERS:
        raise RuntimeError(f"Unsupported provider: {provider}")
    ttl = CACHE_TTL.get(provider, 60)
    cached = load_cache(f"artists-{provider}", ttl, refresh)
    if cached is not None:
        return cached

    ensure_running()
    res = remote_call("provider.artists", {"provider": provider, "limit": MAX_ITEMS}, timeout=15)
    items = []
    for a in (res.get("items") or [])[:MAX_ITEMS]:
        if not isinstance(a, dict):
            continue
        aid = str(a.get("id") or "")
        name = clean(a.get("name") or aid, 90)
        if not aid or not name:
            continue
        count = a.get("album_count")
        items.append({
            "id": aid[:200],
            "name": name,
            "provider": provider,
            "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
        })
    payload = {"ok": True, "provider": provider, "artists": items}
    save_cache(f"artists-{provider}", ttl, payload)
    return payload


def fetch_albums(provider, refresh=False):
    if provider not in VALID_PROVIDERS:
        raise RuntimeError(f"Unsupported provider: {provider}")
    ttl = CACHE_TTL.get(provider, 60)
    cached = load_cache(f"albums-{provider}", ttl, refresh)
    if cached is not None:
        return cached

    ensure_running()
    res = remote_call("provider.albums", {"provider": provider, "limit": MAX_ITEMS}, timeout=15)
    payload = {
        "ok": True,
        "provider": provider,
        "albums": normalize_albums(res.get("items"), provider),
    }
    save_cache(f"albums-{provider}", ttl, payload)
    return payload


def fetch_artist_albums(provider, artist_id):
    if provider not in VALID_PROVIDERS:
        raise RuntimeError(f"Unsupported provider: {provider}")
    ensure_running()
    res = remote_call(
        "provider.artist_albums",
        {"provider": provider, "artist": str(artist_id), "limit": MAX_ITEMS},
        timeout=15,
    )
    return {
        "ok": True,
        "provider": provider,
        "artist": str(artist_id)[:200],
        "albums": normalize_albums(res.get("items"), provider),
    }


def fetch_tracks(provider, playlist_id):
    if provider not in VALID_PROVIDERS:
        raise RuntimeError(f"Unsupported provider: {provider}")
    ensure_running()
    res = remote_call(
        "provider.tracks",
        {"provider": provider, "playlist": str(playlist_id), "limit": 200},
        timeout=15,
    )
    return {
        "ok": True,
        "provider": provider,
        "playlist": str(playlist_id)[:200],
        "tracks": normalize_tracks(res.get("items") or res.get("tracks")),
    }


def fetch_album_tracks(provider, album_id):
    if provider not in VALID_PROVIDERS:
        raise RuntimeError(f"Unsupported provider: {provider}")
    ensure_running()
    res = remote_call(
        "provider.album_tracks",
        {"provider": provider, "album": str(album_id), "limit": 200},
        timeout=15,
    )
    return {
        "ok": True,
        "provider": provider,
        "album": str(album_id)[:200],
        "tracks": normalize_tracks(res.get("items") or res.get("tracks")),
    }


def load_and_play(params):
    ensure_running()
    remote_call("queue.load", params, timeout=20)
    snap = build_snapshot()
    if snap.get("state") != "playing":
        try:
            remote_call("player.play", {}, timeout=5)
            snap = build_snapshot()
        except Exception:
            pass
    return snap


def main():
    args = sys.argv[1:]
    if not args:
        print(json.dumps({"ok": False, "error": "missing command"}))
        return 1
    cmd = args[0]
    try:
        if cmd == "snapshot":
            out = build_snapshot()
        elif cmd == "playlists":
            if len(args) < 2:
                raise RuntimeError("usage: playlists <provider> [--refresh]")
            out = fetch_playlists(args[1], refresh=("--refresh" in args[2:]))
        elif cmd == "artists":
            if len(args) < 2:
                raise RuntimeError("usage: artists <provider> [--refresh]")
            out = fetch_artists(args[1], refresh=("--refresh" in args[2:]))
        elif cmd == "albums":
            if len(args) < 2:
                raise RuntimeError("usage: albums <provider> [--refresh]")
            out = fetch_albums(args[1], refresh=("--refresh" in args[2:]))
        elif cmd == "artist-albums":
            if len(args) < 3:
                raise RuntimeError("usage: artist-albums <provider> <artist_id>")
            out = fetch_artist_albums(args[1], args[2])
        elif cmd == "tracks":
            if len(args) < 3:
                raise RuntimeError("usage: tracks <provider> <playlist_id>")
            out = fetch_tracks(args[1], args[2])
        elif cmd == "album-tracks":
            if len(args) < 3:
                raise RuntimeError("usage: album-tracks <provider> <album_id>")
            out = fetch_album_tracks(args[1], args[2])
        elif cmd == "play-queue":
            if len(args) < 2:
                raise RuntimeError("usage: play-queue <index>")
            ensure_running()
            remote_call("queue.play", {"index": int(args[1])}, timeout=8)
            out = build_snapshot()
        elif cmd == "play-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: play-playlist <provider> <playlist_id> [index]")
            params = {"provider": args[1], "playlist": args[2]}
            if len(args) >= 4 and args[3] != "":
                params["index"] = int(args[3])
            out = load_and_play(params)
        elif cmd == "play-album":
            if len(args) < 3:
                raise RuntimeError("usage: play-album <provider> <album_id> [index]")
            params = {"provider": args[1], "album": args[2]}
            if len(args) >= 4 and args[3] != "":
                params["index"] = int(args[3])
            out = load_and_play(params)
        elif cmd in ("toggle", "next", "prev", "play", "pause"):
            ensure_running()
            remote_call(f"player.{cmd}", {}, timeout=6)
            out = build_snapshot()
        elif cmd == "shuffle":
            ensure_running()
            snap = build_snapshot()
            remote_call("queue.shuffle", {"enabled": not snap.get("shuffle")}, timeout=5)
            out = build_snapshot()
        elif cmd == "repeat":
            ensure_running()
            snap = build_snapshot()
            cur = (snap.get("repeat") or "off").lower()
            nxt = "all" if cur == "off" else ("one" if cur == "all" else "off")
            remote_call("queue.repeat", {"mode": nxt}, timeout=5)
            out = build_snapshot()
        else:
            raise RuntimeError(f"unknown command: {cmd}")
        print(json.dumps(out, ensure_ascii=False))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": clean(exc, 180)}))
        return 0


if __name__ == "__main__":
    sys.exit(main())
