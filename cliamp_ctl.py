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
SPOTIFY_CREDS_FILE = os.path.join(HOME, ".config", "cliamp", "spotify_credentials.json")
CACHE_DIR = os.path.join(HOME, ".cache", "omarchy", "cliamp-popup")
STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"),
    "omarchy",
)
SOURCES_FILE = os.path.join(STATE_DIR, "cliamp-sources.json")
QUICKPLAY_FILE = os.path.join(STATE_DIR, "cliamp-quickplay.json")
VISUALIZER_FILE = os.path.join(STATE_DIR, "cliamp-visualizer.json")
PODCASTS_FILE = os.path.join(STATE_DIR, "cliamp-podcasts.json")

PROVIDER_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,63}$")
VISUALIZER_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 _.-]{0,47}$")
FALLBACK_VISUALIZERS = [
    "Bars", "BarsDot", "Rain", "BarsOutline", "Bricks",
    "Columns", "ClassicPeak", "Wave", "Scatter", "Flame",
    "Retro", "Pulse", "Matrix", "Binary", "Sakura",
    "Firework", "Bubbles", "Logo", "Terrain", "Scope",
    "Heartbeat", "Butterfly", "Ascii", "Firefly", "Mosaic",
    "Sand", "Geyser", "ClassicLED", "Stereo", "Mirror",
    "Omarchy", "RedSector", "YinYang", "Ethereal", "DreamWarp",
    "EmberScope", "FractalBloom", "LightSynth", "PetalStream", "ScopeForms",
    "SmokeChasers", "Transmute", "WaveSheet", "IonCloud", "None",
]
DEFAULT_SOURCE_ORDER = ["queue", "spotify", "local", "navidrome", "cliamp", "ytmusic"]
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
    chosen = [pid for pid in DEFAULT_SOURCE_ORDER if pid == "queue" or pid in avail_set]
    if len(chosen) > 1:
        return chosen
    return ["queue"] + avail_ids[:5]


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
                    if (pid == "queue" or pid in avail_set) and pid not in seen:
                        cleaned.append(pid)
                        seen.add(pid)
                if "queue" not in seen:
                    cleaned.insert(0, "queue")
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


def load_quickplay_path():
    if os.path.isfile(QUICKPLAY_FILE):
        try:
            with open(QUICKPLAY_FILE, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            if isinstance(data, dict):
                return str(data.get("path") or "")
        except (OSError, ValueError):
            pass
    return ""


def save_quickplay_path(path):
    try:
        os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
        if not path:
            if os.path.isfile(QUICKPLAY_FILE):
                os.remove(QUICKPLAY_FILE)
            return
        tmp = QUICKPLAY_FILE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump({"path": str(path)}, fh)
        os.replace(tmp, QUICKPLAY_FILE)
    except OSError:
        pass


def load_saved_visualizer():
    if os.path.isfile(VISUALIZER_FILE):
        try:
            with open(VISUALIZER_FILE, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            if isinstance(data, dict):
                name = str(data.get("visualizer") or "").strip()
                if VISUALIZER_RE.match(name):
                    return name
        except (OSError, ValueError):
            pass
    return "Rain"


def save_visualizer_name(name):
    if not VISUALIZER_RE.match(str(name or "")):
        return
    try:
        os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
        tmp = VISUALIZER_FILE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump({"visualizer": str(name)}, fh)
        os.replace(tmp, VISUALIZER_FILE)
    except OSError:
        pass


def load_saved_podcasts():
    if not os.path.isfile(PODCASTS_FILE):
        return []
    try:
        with open(PODCASTS_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        raw = data.get("items") if isinstance(data, dict) else data
        if not isinstance(raw, list):
            return []
        out = []
        seen = set()
        for entry in raw[:200]:
            if not isinstance(entry, dict):
                continue
            pid = str(entry.get("id") or "").strip()
            if not pid or pid in seen:
                continue
            seen.add(pid)
            out.append(entry)
        return out
    except (OSError, ValueError):
        return []


def save_saved_podcasts(items):
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    tmp = PODCASTS_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump({"items": items[:200]}, fh, indent=2)
    os.replace(tmp, PODCASTS_FILE)


def public_podcast_items(saved):
    out = []
    for entry in saved:
        out.append({k: v for k, v in entry.items() if k != "raw"})
    return out


def add_saved_podcast(query, track_index):
    q = clean(query, 120)
    raw = load_search_raw_item("podcast", q, int(track_index))
    meta = raw.get("provider_meta") if isinstance(raw.get("provider_meta"), dict) else {}
    path = str(raw.get("path") or "")
    kind_raw = str(meta.get("kind") or "").strip().lower()
    title = clean(raw.get("title") or raw.get("name") or os.path.basename(path), 100)
    artist = clean(raw.get("artist") or "", 70)
    album = clean(raw.get("album") or "", 80)
    art_url = clean_art_url(raw.get("album_art_url") or raw.get("cover_art_url") or "") or youtube_thumb_url(path)
    is_spotify_ep = ":episode:" in path or ":show:" in path or kind_raw in ("episode", "show")

    if kind_raw == "album" or (not is_spotify_ep and meta.get("albumID")):
        pid = str(meta.get("albumID") or path)[:200]
        if not pid or not title:
            raise RuntimeError("Invalid podcast show")
        entry = {
            "kind": "album",
            "id": pid,
            "name": title,
            "artist": artist,
            "year": 0,
            "count": -1,
            "artUrl": art_url,
            "provider": "podcast",
            "source": "podcast",
        }
    else:
        pid = path[:300]
        if not pid or not title:
            raise RuntimeError("Invalid podcast episode")
        display_artist = artist or album
        if is_spotify_ep:
            display_artist = f"{display_artist} · Spotify" if display_artist else "Spotify Podcast"
        entry = {
            "kind": "track",
            "id": pid,
            "title": title,
            "name": title,
            "artist": display_artist,
            "album": album,
            "artUrl": art_url,
            "duration": fmt_dur(raw.get("duration") or raw.get("duration_secs")),
            "provider": "spotify" if is_spotify_ep else "podcast",
            "source": "spotify" if is_spotify_ep else "podcast",
            "raw": strip_track_index(raw),
        }

    saved = load_saved_podcasts()
    if not any(x.get("id") == entry["id"] for x in saved):
        saved.insert(0, entry)
        save_saved_podcasts(saved)
    return {
        "ok": True,
        "provider": "podcast",
        "playlists": public_podcast_items(saved),
        "addedTitle": title,
        "podcastId": entry["id"],
    }


def remove_saved_podcast(podcast_id):
    pid = str(podcast_id or "").strip()
    if not pid:
        raise RuntimeError("Missing podcast id")
    saved = load_saved_podcasts()
    removed_title = ""
    kept = []
    for entry in saved:
        if str(entry.get("id") or "") == pid:
            removed_title = str(entry.get("name") or entry.get("title") or "")
        else:
            kept.append(entry)
    save_saved_podcasts(kept)
    return {
        "ok": True,
        "provider": "podcast",
        "playlists": public_podcast_items(kept),
        "removedTitle": removed_title,
        "podcastId": pid,
    }


def find_saved_podcast_raw(podcast_id):
    pid = str(podcast_id or "").strip()
    for entry in load_saved_podcasts():
        if str(entry.get("id") or "") == pid and isinstance(entry.get("raw"), dict):
            return entry["raw"]
    raise RuntimeError("Saved podcast episode not found")


def fetch_visualizers():
    """Return (active_name, list_of_preset_names) from cliamp, with local fallback."""
    try:
        res = remote_call("visualizer.list", {}, timeout=4)
        raw = res.get("items") or []
    except Exception:
        return load_saved_visualizer(), list(FALLBACK_VISUALIZERS)

    names = []
    seen = set()
    active = ""
    for item in raw[:128]:
        if not isinstance(item, dict):
            continue
        name = clean(item.get("name") or "", 48)
        if not name or name in seen or not VISUALIZER_RE.match(name):
            continue
        seen.add(name)
        names.append(name)
        if item.get("active"):
            active = name
    if not names:
        return load_saved_visualizer(), list(FALLBACK_VISUALIZERS)
    if not active:
        saved = load_saved_visualizer()
        active = saved if saved in seen else names[0]
    save_visualizer_name(active)
    return active, names


def set_visualizer_preset(name):
    target = clean(name or "", 48)
    if not VISUALIZER_RE.match(target):
        raise RuntimeError(f"Invalid visualizer: {name}")
    try:
        ensure_running()
        remote_call("visualizer.set", {"name": target}, timeout=5)
    except Exception:
        pass
    save_visualizer_name(target)
    active, names = fetch_visualizers()
    if target in names:
        active = target
    return {"ok": True, "visualizer": active, "visualizers": names}


def step_visualizer_preset(delta):
    try:
        ensure_running()
    except Exception:
        pass
    active, names = fetch_visualizers()
    if not names:
        names = list(FALLBACK_VISUALIZERS)
    try:
        idx = names.index(active)
    except ValueError:
        idx = 0
    nxt = names[(idx + int(delta)) % len(names)]
    if int(delta) == 1:
        try:
            res = remote_call("visualizer.next", {}, timeout=5)
            returned = clean(res.get("name") or res.get("visualizer") or "", 48)
            if returned and VISUALIZER_RE.match(returned):
                nxt = returned
        except Exception:
            pass
    else:
        try:
            remote_call("visualizer.set", {"name": nxt}, timeout=5)
        except Exception:
            pass
    save_visualizer_name(nxt)
    return {"ok": True, "visualizer": nxt, "visualizers": names}


def clean(text, limit=110):
    s = re.sub(r"[\x00-\x1f\x7f]", " ", str(text or ""))
    return re.sub(r"\s+", " ", s).strip()[:limit]


def clean_art_url(url):
    s = re.sub(r"[\x00-\x1f\x7f]", "", str(url or "")).strip()
    if not s or len(s) > 2048:
        return ""
    low = s.lower()
    if low.startswith("http://") or low.startswith("https://") or low.startswith("file://"):
        return s
    return ""


YT_ID_RE = re.compile(
    r"(?:youtube\.com/watch\?[^#\s]*\bv=|youtu\.be/|youtube\.com/shorts/)([A-Za-z0-9_-]{11})"
)


def youtube_thumb_url(path):
    m = YT_ID_RE.search(str(path or ""))
    if not m:
        return ""
    return f"https://i.ytimg.com/vi/{m.group(1)}/mqdefault.jpg"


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
        album = clean(t.get("album") or "", 80)
        art_url = clean_art_url(t.get("album_art_url") or t.get("cover_art_url") or "") or youtube_thumb_url(t.get("path"))
        out.append({
            "index": int(idx),
            "title": title or f"Track {int(idx) + 1}",
            "artist": artist,
            "album": album,
            "artUrl": art_url,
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
        art_url = clean_art_url(a.get("album_art_url") or a.get("cover_art_url") or "")
        out.append({
            "id": aid[:200],
            "name": name,
            "artist": clean(a.get("artist") or "", 70),
            "year": int(year) if isinstance(year, (int, float)) and year > 0 else 0,
            "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
            "artUrl": art_url,
            "provider": provider,
        })
    return out


def spotify_signed_in(available_providers=None):
    if available_providers is not None:
        if not any(isinstance(p, dict) and p.get("id") == "spotify" for p in available_providers):
            return False
    if not os.path.isfile(SPOTIFY_CREDS_FILE):
        return False
    try:
        if os.path.getsize(SPOTIFY_CREDS_FILE) <= 2:
            return False
        with open(SPOTIFY_CREDS_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        return isinstance(data, dict) and bool(data.get("refresh_token") or data.get("data") or data.get("username"))
    except (OSError, ValueError):
        return False


def build_snapshot():
    ensure_running()
    snap = run_cliamp(["remote", "state"], timeout=4)
    q_res = remote_call("queue.list", {"limit": 200}, timeout=5)
    raw_items = q_res.get("items") or q_res.get("tracks") or []

    player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
    q_meta = snap.get("queue") if isinstance(snap.get("queue"), dict) else {}
    track_obj = snap.get("track") if isinstance(snap.get("track"), dict) else {}

    idx = q_meta.get("index")
    if idx is None:
        idx = q_res.get("index", -1)
    idx = int(idx)

    # Hide ephemeral left-click track from the Queue list (only right-click "Add to queue" belongs in Queue)
    qp_path = load_quickplay_path()
    hide_idx = -1
    if qp_path:
        qp_indices = []
        for i, item in enumerate(raw_items):
            if not isinstance(item, dict):
                continue
            item_idx = int(item.get("index")) if item.get("index") is not None else i
            if str(item.get("path") or "") == qp_path:
                qp_indices.append(item_idx)
        if not qp_indices:
            save_quickplay_path("")
        elif idx in qp_indices:
            hide_idx = idx
        else:
            # Playback moved on to a real queued song; clean up the finished ephemeral track
            try:
                remote_call("queue.remove", {"index": qp_indices[0]}, timeout=5)
                save_quickplay_path("")
                snap = run_cliamp(["remote", "state"], timeout=4)
                q_res = remote_call("queue.list", {"limit": 200}, timeout=5)
                raw_items = q_res.get("items") or q_res.get("tracks") or []
                player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
                q_meta = snap.get("queue") if isinstance(snap.get("queue"), dict) else {}
                track_obj = snap.get("track") if isinstance(snap.get("track"), dict) else {}
                idx = q_meta.get("index")
                if idx is None:
                    idx = q_res.get("index", -1)
                idx = int(idx)
            except Exception:
                hide_idx = qp_indices[0]

    all_queue = normalize_tracks(raw_items)
    visible_queue = [t for t in all_queue if t["index"] != hide_idx]

    cur_track_obj = q_meta.get("current") if isinstance(q_meta.get("current"), dict) else {}
    title = clean(track_obj.get("title") or cur_track_obj.get("title") or "", 100)
    artist = clean(track_obj.get("artist") or cur_track_obj.get("artist") or "", 70)
    album = clean(track_obj.get("album") or cur_track_obj.get("album") or "", 80)
    art_url = clean_art_url(
        track_obj.get("album_art_url")
        or track_obj.get("cover_art_url")
        or cur_track_obj.get("album_art_url")
        or cur_track_obj.get("cover_art_url")
        or ""
    )
    if not title or not art_url or not album:
        for t in all_queue:
            if t["index"] == idx:
                if not title:
                    title = t["title"]
                if not artist:
                    artist = t["artist"]
                if not album:
                    album = t.get("album") or ""
                if not art_url:
                    art_url = t.get("artUrl") or ""
                break

    available_providers = fetch_available_providers()
    enabled_sources = load_enabled_sources(available_providers)
    settings_obj = snap.get("settings") if isinstance(snap.get("settings"), dict) else {}
    vis_active, vis_list = fetch_visualizers()
    snap_vis = clean(settings_obj.get("visualizer") or "", 48)
    if snap_vis and VISUALIZER_RE.match(snap_vis):
        vis_active = snap_vis
        save_visualizer_name(vis_active)

    return {
        "ok": True,
        "state": clean(player.get("state") or "stopped", 20).lower(),
        "title": title,
        "artist": artist,
        "album": album,
        "artUrl": art_url,
        "index": idx,
        "shuffle": bool(q_meta.get("shuffle", False)),
        "repeat": clean(q_meta.get("repeat") or "off", 16).capitalize(),
        "position": int(float(player.get("position") or 0)),
        "duration": int(float(player.get("duration") or track_obj.get("duration") or 0)),
        "visualizer": vis_active,
        "visualizers": vis_list,
        "spotifySignedIn": spotify_signed_in(available_providers),
        "queue": visible_queue,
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
    if provider == "podcast":
        return {"ok": True, "provider": "podcast", "playlists": public_podcast_items(load_saved_podcasts())}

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
            "artUrl": clean_art_url(p.get("album_art_url") or p.get("cover_art_url") or ""),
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


def save_search_cache(provider, query, raw_items):
    try:
        os.makedirs(CACHE_DIR, mode=0o700, exist_ok=True)
        cpath = os.path.join(CACHE_DIR, "search-last.json")
        tmp = cpath + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump({"provider": provider, "query": query, "items": raw_items[:80]}, fh)
        os.replace(tmp, cpath)
    except OSError:
        pass


def load_search_raw_item(provider, query, track_index):
    idx = int(track_index)
    cpath = os.path.join(CACHE_DIR, "search-last.json")
    if os.path.isfile(cpath):
        try:
            with open(cpath, "r", encoding="utf-8") as fh:
                cached = json.load(fh)
            if (
                isinstance(cached, dict)
                and cached.get("provider") == provider
                and cached.get("query") == query
                and isinstance(cached.get("items"), list)
            ):
                if 0 <= idx < len(cached["items"]) and isinstance(cached["items"][idx], dict):
                    return cached["items"][idx]
                for t in cached["items"]:
                    if isinstance(t, dict) and t.get("index") == idx:
                        return t
        except (OSError, ValueError):
            pass
    return fetch_raw_track("provider.search", {"provider": provider, "query": query}, idx)


def fetch_spotify_search_pages(query, need_episodes=False):
    res1 = remote_call(
        "provider.search",
        {"provider": "spotify", "query": query, "offset": 0, "limit": 100},
        timeout=20,
    )
    raw = [t for t in (res1.get("items") or res1.get("tracks") or []) if isinstance(t, dict)]
    if need_episodes and res1.get("next_offset") is not None:
        try:
            res2 = remote_call(
                "provider.search",
                {"provider": "spotify", "query": query, "offset": int(res1["next_offset"]), "limit": 100},
                timeout=20,
            )
            raw.extend(t for t in (res2.get("items") or res2.get("tracks") or []) if isinstance(t, dict))
        except Exception:
            pass

    albums, tracks, episodes = [], [], []
    for item in raw:
        meta = item.get("provider_meta") if isinstance(item.get("provider_meta"), dict) else {}
        path = str(item.get("path") or "")
        kind_raw = str(meta.get("kind") or "").strip().lower()
        if ":episode:" in path or ":show:" in path or kind_raw in ("episode", "show"):
            episodes.append(item)
        elif kind_raw == "album" or path.startswith("spotify:album:"):
            albums.append(item)
        else:
            tracks.append(item)
    return albums, tracks, episodes


def normalize_search_items(raw_items, provider):
    out = []
    for i, item in enumerate((raw_items or [])[:80]):
        if not isinstance(item, dict):
            continue
        idx = i
        meta = item.get("provider_meta") if isinstance(item.get("provider_meta"), dict) else {}
        path = str(item.get("path") or "")
        kind_raw = str(meta.get("kind") or "").strip().lower()
        title = clean(item.get("title") or item.get("name") or os.path.basename(path), 100)
        artist = clean(item.get("artist") or "", 70)
        album = clean(item.get("album") or "", 80)
        art_url = clean_art_url(item.get("album_art_url") or item.get("cover_art_url") or "") or youtube_thumb_url(path)
        item_provider = str(item.get("_source") or provider)
        is_spotify_ep = ":episode:" in path or ":show:" in path or kind_raw in ("episode", "show")

        if kind_raw == "album" or path.startswith("spotify:album:"):
            album_id = str(meta.get("albumID") or (path.split(":")[-1] if path.startswith("spotify:album:") else "") or "")
            if not album_id or not title:
                continue
            year = item.get("year")
            count = item.get("track_count")
            out.append({
                "kind": "album",
                "index": idx,
                "id": album_id[:200],
                "name": title,
                "artist": artist,
                "year": int(year) if isinstance(year, (int, float)) and year > 0 else 0,
                "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
                "artUrl": art_url,
                "provider": item_provider,
                "source": item_provider,
            })
        else:
            display_artist = artist or album
            if provider == "podcast" and is_spotify_ep:
                display_artist = f"{display_artist} · Spotify" if display_artist else "Spotify Podcast"
            out.append({
                "kind": "track",
                "index": idx,
                "id": path[:300],
                "title": title or f"Track {idx + 1}",
                "artist": display_artist,
                "album": album,
                "artUrl": art_url,
                "duration": fmt_dur(item.get("duration") or item.get("duration_secs")),
                "provider": item_provider,
                "source": "spotify" if is_spotify_ep else item_provider,
            })
    return out


def search_provider(provider, query):
    provider = validate_provider(provider)
    q = clean(query, 120)
    if not q:
        return {"ok": True, "provider": provider, "query": "", "items": []}
    ensure_running()

    if provider == "spotify":
        albums, tracks, _ = fetch_spotify_search_pages(q, need_episodes=False)
        raw = tracks[:18] + albums[:15]
        save_search_cache(provider, q, raw)
        return {
            "ok": True,
            "provider": provider,
            "query": q,
            "items": normalize_search_items(raw, provider),
        }

    if provider == "podcast":
        combined = []
        try:
            res = remote_call(
                "provider.search",
                {"provider": "podcast", "query": q, "limit": 20},
                timeout=20,
            )
            for t in (res.get("items") or res.get("tracks") or [])[:20]:
                if isinstance(t, dict):
                    entry = dict(t)
                    entry["_source"] = "podcast"
                    combined.append(entry)
        except Exception:
            pass

        spotify_included = False
        if spotify_signed_in():
            try:
                _, _, episodes = fetch_spotify_search_pages(q, need_episodes=True)
                for ep in episodes[:25]:
                    entry = dict(ep)
                    entry["_source"] = "spotify"
                    combined.append(entry)
                spotify_included = len(episodes) > 0
            except Exception:
                pass

        # Strip private helper key before caching raw cliamp track dicts
        clean_raw = [{k: v for k, v in item.items() if k != "_source"} for item in combined]
        save_search_cache(provider, q, clean_raw)
        return {
            "ok": True,
            "provider": provider,
            "query": q,
            "spotifyIncluded": spotify_included,
            "items": normalize_search_items(combined, provider),
        }

    res = remote_call(
        "provider.search",
        {"provider": provider, "query": q, "limit": 30},
        timeout=20,
    )
    raw = [t for t in (res.get("items") or res.get("tracks") or [])[:60] if isinstance(t, dict)]
    save_search_cache(provider, q, raw)
    return {
        "ok": True,
        "provider": provider,
        "query": q,
        "items": normalize_search_items(raw, provider),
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


def enqueue_raw_track(raw, play_next=False):
    raw_path = str(raw.get("path") or "")
    prev_qp = load_quickplay_path()
    # If the user explicitly queues the currently quick-played track, promote it instead of duplicating
    if raw_path and raw_path == prev_qp and not play_next:
        save_quickplay_path("")
    else:
        add_params = {"tracks": [strip_track_index(raw)]}
        if play_next:
            add_params["next"] = True
        remote_call("queue.add", add_params, timeout=12)
    snap = build_snapshot()
    snap["addedTitle"] = clean(raw.get("title") or raw.get("name") or "", 90)
    return snap


def enqueue_single_track(provider, method, params, track_index, play_next=False):
    provider = validate_provider(provider)
    raw = fetch_raw_track(method, params, track_index)
    return enqueue_raw_track(raw, play_next=play_next)


def play_raw_track(raw):
    """Play a single track without dumping its entire playlist/album into the queue.
    Replaces any previously quick-played track so browsing/clicking tracks never piles up in the queue."""
    raw_path = str(raw.get("path") or "")
    prev_path = load_quickplay_path()

    # Check if this exact track is already the active track in cliamp
    q_before = remote_call("queue.list", {"limit": 200}, timeout=5)
    cur_idx = q_before.get("index", -1)
    before_items = q_before.get("items") or q_before.get("tracks") or []
    if raw_path and isinstance(cur_idx, int) and 0 <= cur_idx < len(before_items):
        cur_item = before_items[cur_idx]
        if isinstance(cur_item, dict) and str(cur_item.get("path") or "") == raw_path:
            remote_call("queue.play", {"index": cur_idx}, timeout=8)
            return build_snapshot()

    # Insert just this one track next and start playing it immediately
    remote_call("queue.add", {"tracks": [strip_track_index(raw)], "next": True, "play": True}, timeout=12)

    # Remove the previously quick-played track (if any) so clicked tracks never accumulate in the queue
    if prev_path and prev_path != raw_path:
        q_after = remote_call("queue.list", {"limit": 200}, timeout=5)
        new_cur = q_after.get("index", -1)
        after_items = q_after.get("items") or q_after.get("tracks") or []
        for i, item in enumerate(after_items):
            if not isinstance(item, dict):
                continue
            item_idx = item.get("index")
            idx = int(item_idx) if item_idx is not None else i
            if idx == new_cur:
                continue
            if str(item.get("path") or "") == prev_path:
                try:
                    remote_call("queue.remove", {"index": idx}, timeout=6)
                except Exception:
                    pass
                break

    save_quickplay_path(raw_path)
    return build_snapshot()


def play_single_track(provider, method, params, track_index):
    provider = validate_provider(provider)
    raw = fetch_raw_track(method, params, track_index)
    return play_raw_track(raw)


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
    save_quickplay_path("")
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
        elif cmd == "search":
            if len(args) < 3:
                raise RuntimeError("usage: search <provider> <query>")
            out = search_provider(args[1], args[2])
        elif cmd == "play-search-track":
            if len(args) < 4:
                raise RuntimeError("usage: play-search-track <provider> <query> <index>")
            prov = validate_provider(args[1])
            q = clean(args[2], 120)
            ensure_running()
            raw = load_search_raw_item(prov, q, int(args[3]))
            out = play_raw_track(raw)
        elif cmd == "enqueue-search-track":
            if len(args) < 4:
                raise RuntimeError("usage: enqueue-search-track <provider> <query> <index> [--next]")
            prov = validate_provider(args[1])
            q = clean(args[2], 120)
            ensure_running()
            raw = load_search_raw_item(prov, q, int(args[3]))
            out = enqueue_raw_track(raw, play_next=("--next" in args[4:]))
        elif cmd == "add-podcast":
            if len(args) < 3:
                raise RuntimeError("usage: add-podcast <query> <index>")
            out = add_saved_podcast(args[1], int(args[2]))
        elif cmd == "remove-podcast":
            if len(args) < 2:
                raise RuntimeError("usage: remove-podcast <podcast_id>")
            out = remove_saved_podcast(args[1])
        elif cmd == "play-saved-podcast":
            if len(args) < 2:
                raise RuntimeError("usage: play-saved-podcast <podcast_id>")
            ensure_running()
            out = play_raw_track(find_saved_podcast_raw(args[1]))
        elif cmd == "enqueue-saved-podcast":
            if len(args) < 2:
                raise RuntimeError("usage: enqueue-saved-podcast <podcast_id> [--next]")
            ensure_running()
            out = enqueue_raw_track(find_saved_podcast_raw(args[1]), play_next=("--next" in args[2:]))
        elif cmd == "play-queue":
            if len(args) < 2:
                raise RuntimeError("usage: play-queue <index>")
            ensure_running()
            target_idx = int(args[1])
            remote_call("queue.play", {"index": target_idx}, timeout=8)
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
            snap = run_cliamp(["remote", "state"], timeout=4)
            player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
            q_meta = snap.get("queue") if isinstance(snap.get("queue"), dict) else {}
            state_str = str(player.get("state") or "").lower()
            q_res = remote_call("queue.list", {"limit": 500}, timeout=5)
            raw_items = q_res.get("items") or q_res.get("tracks") or []
            cur_idx = q_meta.get("index")
            if cur_idx is None:
                cur_idx = q_res.get("index", -1)
            cur_idx = int(cur_idx) if cur_idx is not None else -1

            if state_str == "playing" and 0 <= cur_idx < len(raw_items):
                # Keep the currently playing track uninterrupted; remove all other queued tracks top-down
                cur_item = raw_items[cur_idx]
                cur_path = str(cur_item.get("path") or "") if isinstance(cur_item, dict) else ""
                indices = []
                for i, item in enumerate(raw_items):
                    item_idx = int(item.get("index")) if isinstance(item, dict) and item.get("index") is not None else i
                    if item_idx != cur_idx:
                        indices.append(item_idx)
                for rm_idx in sorted(indices, reverse=True):
                    remote_call("queue.remove", {"index": rm_idx}, timeout=6)
                save_quickplay_path(cur_path)
            else:
                save_quickplay_path("")
                remote_call("queue.clear", {}, timeout=8)
            out = build_snapshot()
        elif cmd == "play-playlist-track":
            if len(args) < 4:
                raise RuntimeError("usage: play-playlist-track <provider> <playlist_id> <index>")
            out = play_single_track(
                args[1],
                "provider.tracks",
                {"provider": validate_provider(args[1]), "playlist": str(args[2])},
                int(args[3]),
            )
        elif cmd == "play-album-track":
            if len(args) < 4:
                raise RuntimeError("usage: play-album-track <provider> <album_id> <index>")
            out = play_single_track(
                args[1],
                "provider.album_tracks",
                {"provider": validate_provider(args[1]), "album": str(args[2])},
                int(args[3]),
            )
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
            if pid == "queue":
                raise RuntimeError("Queue cannot be removed")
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
        elif cmd == "set-sources":
            ensure_running()
            avail = fetch_available_providers()
            avail_set = {p["id"] for p in avail}
            ordered = []
            seen = set()
            for raw_pid in args[1:65]:
                pid = validate_provider(raw_pid)
                if (pid == "queue" or pid in avail_set) and pid not in seen:
                    ordered.append(pid)
                    seen.add(pid)
            if "queue" not in seen:
                ordered.insert(0, "queue")
            save_enabled_sources(ordered)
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
        elif cmd == "visualizers":
            active, names = fetch_visualizers()
            out = {"ok": True, "visualizer": active, "visualizers": names}
        elif cmd == "set-visualizer":
            if len(args) < 2:
                raise RuntimeError("usage: set-visualizer <name>")
            vis_res = set_visualizer_preset(args[1])
            try:
                out = build_snapshot()
                out["visualizer"] = vis_res["visualizer"]
                out["visualizers"] = vis_res["visualizers"]
            except Exception:
                out = vis_res
        elif cmd == "next-visualizer":
            out = step_visualizer_preset(1)
        elif cmd == "prev-visualizer":
            out = step_visualizer_preset(-1)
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
