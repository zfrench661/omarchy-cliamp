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
STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"),
    "omarchy",
)
SOURCES_FILE = os.path.join(STATE_DIR, "cliamp-sources.json")

PROVIDER_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,63}$")
DEFAULT_SOURCE_ORDER = ["spotify", "local", "navidrome", "cliamp", "ytmusic"]
FALLBACK_PROVIDERS = [
    {"id": "spotify", "name": "Spotify", "artists": False, "albums": False},
    {"id": "local", "name": "Local", "artists": False, "albums": False},
    {"id": "navidrome", "name": "Navidrome", "artists": True, "albums": True},
    {"id": "cliamp", "name": "Cliamp Radio", "artists": False, "albums": False},
    {"id": "ytmusic", "name": "YT Music", "artists": False, "albums": False},
]
FRIENDLY_LABELS = {
    "spotify": "Spotify",
    "local": "Local",
    "navidrome": "Navidrome",
    "cliamp": "Cliamp Radio",
    "radio": "Radio",
    "podcast": "Podcasts",
    "ytmusic": "YT Music",
    "yt": "YouTube (All)",
    "youtube": "YouTube",
}
CACHE_TTL = {
    "local": 0,
    "navidrome": 60,
    "spotify": 120,
    "cliamp": 300,
    "ytmusic": 180,
}
MAX_ITEMS = 500


def validate_provider(provider):
    p = str(provider or "").strip().lower()
    if not PROVIDER_RE.match(p):
        raise RuntimeError(f"Unsupported provider: {provider}")
    return p


def fetch_available_providers():
    try:
        res = remote_call("provider.list", {}, timeout=4)
        raw = res.get("items") or []
    except Exception:
        return list(FALLBACK_PROVIDERS)

    out = []
    seen = set()
    for item in raw[:64]:
        if not isinstance(item, dict):
            continue
        pid = str(item.get("key") or item.get("id") or "").strip().lower()
        if not pid or pid in seen or not PROVIDER_RE.match(pid):
            continue
        seen.add(pid)
        raw_name = clean(item.get("name") or pid, 40)
        label = FRIENDLY_LABELS.get(pid, raw_name or pid)
        out.append({
            "id": pid,
            "name": label,
            "artists": bool(item.get("artists", False)),
            "albums": bool(item.get("albums", False)),
        })
    return out if out else list(FALLBACK_PROVIDERS)


def default_sources_for(available):
    avail_ids = [p["id"] for p in available]
    avail_set = set(avail_ids)
    chosen = [pid for pid in DEFAULT_SOURCE_ORDER if pid in avail_set]
    if chosen:
        return chosen
    return avail_ids[:5]


def load_enabled_sources(available):
    avail_set = {p["id"] for p in available}
    if os.path.isfile(SOURCES_FILE):
        try:
            with open(SOURCES_FILE, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            raw = data.get("sources") if isinstance(data, dict) else data
            if isinstance(raw, list):
                cleaned = []
                seen = set()
                for entry in raw[:64]:
                    pid = str(entry or "").strip().lower()
                    if pid in avail_set and pid not in seen:
                        cleaned.append(pid)
                        seen.add(pid)
                return cleaned
        except (OSError, ValueError):
            pass
    return default_sources_for(available)


def save_enabled_sources(sources):
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    tmp = SOURCES_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump({"sources": sources}, fh, indent=2)
    os.replace(tmp, SOURCES_FILE)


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

    available_providers = fetch_available_providers()
    enabled_sources = load_enabled_sources(available_providers)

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
        "availableProviders": available_providers,
        "enabledSources": enabled_sources,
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
    provider = validate_provider(provider)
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
    provider = validate_provider(provider)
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
    provider = validate_provider(provider)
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
    provider = validate_provider(provider)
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
    provider = validate_provider(provider)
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
    provider = validate_provider(provider)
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


def strip_track_index(track):
    return {k: v for k, v in track.items() if k != "index"}


def fetch_raw_track(method, params, track_index):
    ensure_running()
    idx = int(track_index)
    if idx < 0:
        raise RuntimeError("Invalid track index")
    paged = dict(params, offset=idx, limit=1)
    res = remote_call(method, paged, timeout=15)
    items = res.get("items") or res.get("tracks") or []
    for t in items:
        if isinstance(t, dict) and t.get("index") == idx:
            return t
    if len(items) == 1 and isinstance(items[0], dict):
        return items[0]

    # Fallback if a provider ignores offset
    full = dict(params, limit=MAX_ITEMS)
    res_full = remote_call(method, full, timeout=15)
    all_items = res_full.get("items") or res_full.get("tracks") or []
    for t in all_items:
        if isinstance(t, dict) and t.get("index") == idx:
            return t
    if 0 <= idx < len(all_items) and isinstance(all_items[idx], dict):
        return all_items[idx]
    raise RuntimeError("Track not found")


def enqueue_single_track(provider, method, params, track_index, play_next=False):
    provider = validate_provider(provider)
    raw = fetch_raw_track(method, params, track_index)
    add_params = {"tracks": [strip_track_index(raw)]}
    if play_next:
        add_params["next"] = True
    remote_call("queue.add", add_params, timeout=12)
    snap = build_snapshot()
    snap["addedTitle"] = clean(raw.get("title") or raw.get("name") or "", 90)
    return snap


def enqueue_collection(provider, method, params):
    provider = validate_provider(provider)
    ensure_running()
    res = remote_call(method, dict(params, limit=200), timeout=15)
    raw_items = [strip_track_index(t) for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict)]
    if not raw_items:
        raise RuntimeError("No tracks to add")
    remote_call("queue.add", {"tracks": raw_items}, timeout=15)
    snap = build_snapshot()
    snap["addedCount"] = len(raw_items)
    return snap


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
        elif cmd == "play-next-queue":
            if len(args) < 2:
                raise RuntimeError("usage: play-next-queue <index>")
            ensure_running()
            remote_call("playnext.add", {"index": int(args[1])}, timeout=8)
            out = build_snapshot()
        elif cmd == "remove-queue":
            if len(args) < 2:
                raise RuntimeError("usage: remove-queue <index>")
            ensure_running()
            remote_call("queue.remove", {"index": int(args[1])}, timeout=8)
            out = build_snapshot()
        elif cmd == "clear-queue":
            ensure_running()
            remote_call("queue.clear", {}, timeout=8)
            out = build_snapshot()
        elif cmd == "enqueue-playlist-track":
            if len(args) < 4:
                raise RuntimeError("usage: enqueue-playlist-track <provider> <playlist_id> <index> [--next]")
            out = enqueue_single_track(
                args[1],
                "provider.tracks",
                {"provider": validate_provider(args[1]), "playlist": str(args[2])},
                int(args[3]),
                play_next=("--next" in args[4:]),
            )
        elif cmd == "enqueue-album-track":
            if len(args) < 4:
                raise RuntimeError("usage: enqueue-album-track <provider> <album_id> <index> [--next]")
            out = enqueue_single_track(
                args[1],
                "provider.album_tracks",
                {"provider": validate_provider(args[1]), "album": str(args[2])},
                int(args[3]),
                play_next=("--next" in args[4:]),
            )
        elif cmd == "enqueue-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: enqueue-playlist <provider> <playlist_id>")
            out = enqueue_collection(
                args[1],
                "provider.tracks",
                {"provider": validate_provider(args[1]), "playlist": str(args[2])},
            )
        elif cmd == "enqueue-album":
            if len(args) < 3:
                raise RuntimeError("usage: enqueue-album <provider> <album_id>")
            out = enqueue_collection(
                args[1],
                "provider.album_tracks",
                {"provider": validate_provider(args[1]), "album": str(args[2])},
            )
        elif cmd == "add-source":
            if len(args) < 2:
                raise RuntimeError("usage: add-source <provider>")
            pid = validate_provider(args[1])
            ensure_running()
            avail = fetch_available_providers()
            avail_set = {p["id"] for p in avail}
            if pid not in avail_set:
                raise RuntimeError(f"Source not available: {pid}")
            cur = load_enabled_sources(avail)
            if pid not in cur:
                cur.append(pid)
                save_enabled_sources(cur)
            out = build_snapshot()
            out["sourceId"] = pid
        elif cmd == "remove-source":
            if len(args) < 2:
                raise RuntimeError("usage: remove-source <provider>")
            pid = validate_provider(args[1])
            ensure_running()
            avail = fetch_available_providers()
            cur = [s for s in load_enabled_sources(avail) if s != pid]
            save_enabled_sources(cur)
            out = build_snapshot()
            out["sourceId"] = pid
        elif cmd == "reset-sources":
            ensure_running()
            avail = fetch_available_providers()
            save_enabled_sources(default_sources_for(avail))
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
