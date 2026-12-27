#!/usr/bin/env python3
"""JSON bridge between Omarchy's io.github.zfrench661.cliamp popup and cliamp v3 IPC."""

import concurrent.futures
import hashlib
import ipaddress
import importlib.util
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib
import urllib.error
import urllib.parse
import urllib.request
import uuid

_ART_CACHE_MOD = None


def _art_cache():
    global _ART_CACHE_MOD
    if _ART_CACHE_MOD is None:
        mod_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "art_cache.py")
        spec = importlib.util.spec_from_file_location("cliamp_art_cache", mod_path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        _ART_CACHE_MOD = mod
    return _ART_CACHE_MOD


def atomic_write_text(path, content, mode=0o600):
    """Atomically write text to path via an unpredictable 0600 staging file."""
    parent = os.path.dirname(os.path.abspath(path))
    os.makedirs(parent, mode=0o700, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(
        prefix=f".{os.path.basename(path)}.",
        suffix=".tmp",
        dir=parent,
    )
    fd_owned = True
    try:
        os.fchmod(fd, mode)
        fh = os.fdopen(fd, "w", encoding="utf-8")
        fd_owned = False
        with fh:
            fh.write(content)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_path, path)
    except Exception:
        if fd_owned:
            try:
                os.close(fd)
            except OSError:
                pass
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def atomic_write_json(path, obj, mode=0o600, **json_kwargs):
    atomic_write_text(path, json.dumps(obj, **json_kwargs), mode=mode)

HOME = os.path.expanduser("~")
CLIAMP_OPEN = os.path.join(HOME, ".local", "bin", "cliamp-open")
CLIAMP_BIN = os.path.join(HOME, ".local", "bin", "cliamp")
if not os.path.isfile(CLIAMP_BIN):
    CLIAMP_BIN = "cliamp"
SOCK_PATH = os.path.join(HOME, ".config", "cliamp", "cliamp.sock")
CLIAMP_CONFIG_FILE = os.path.join(HOME, ".config", "cliamp", "config.toml")
SPOTIFY_CREDS_FILE = os.path.join(HOME, ".config", "cliamp", "spotify_credentials.json")
CACHE_DIR = os.path.join(HOME, ".cache", "omarchy", "cliamp-popup")
STATE_DIR = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"),
    "omarchy",
)
SOURCES_FILE = os.path.join(STATE_DIR, "cliamp-sources.json")
QUICKPLAY_FILE = os.path.join(STATE_DIR, "cliamp-quickplay.json")
VISUALIZER_FILE = os.path.join(STATE_DIR, "cliamp-visualizer.json")
UI_PREFS_FILE = os.path.join(STATE_DIR, "cliamp-ui-prefs.json")
VALID_POPUP_SCALES = ("auto", "compact", "normal", "large")
VALID_BAR_WIDTH_PRESETS = ("auto", "compact", "medium", "wide")
VALID_TAB_STYLES = ("icons", "labels")
ALLOWED_THEME_IDS: tuple[str, ...] = ("default", "tui")
DEFAULT_HOTKEY = "SUPER + SHIFT + M"
ALLOWED_HOTKEY_MODS = ("SUPER", "CTRL", "ALT", "SHIFT")
HOTKEY_KEY_RE = re.compile(r"^[A-Za-z0-9_]{1,24}$")
HOTKEY_TOGGLE_CMD = "omarchy-shell -q shell toggle io.github.zfrench661.cliamp"
HOTKEY_DESCRIPTION = "Toggle Cliamp [io.github.zfrench661.cliamp]"
HOTKEY_MOD_MASKS = {
    "SHIFT": 1,
    "CTRL": 4,
    "ALT": 8,
    "SUPER": 64,
}
SHELL_CONFIG_FILE = os.path.join(HOME, ".config", "omarchy", "shell.json")


class HotkeyConflictError(RuntimeError):
    """Raised when a requested Hyprland shortcut is already bound by another action."""


def detect_main_monitor() -> str:
    """Resolve the primary/main display name for multi-monitor shortcut routing."""
    hyprctl = find_executable_path(("hyprctl",))
    monitors = []
    if hyprctl:
        try:
            raw = subprocess.check_output(
                [hyprctl, "monitors", "-j"],
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=2,
            )
            parsed = json.loads(raw)
            if isinstance(parsed, list):
                monitors = [m for m in parsed if isinstance(m, dict) and m.get("name")]
        except Exception:
            monitors = []
    if not monitors:
        return ""

    # 1. Prefer the first active monitor explicitly configured for the bar in shell.json
    if os.path.isfile(SHELL_CONFIG_FILE):
        try:
            with open(SHELL_CONFIG_FILE, "r", encoding="utf-8") as fh:
                scfg = json.load(fh)
            bar_cfg = scfg.get("bar") if isinstance(scfg, dict) else None
            pref_list = bar_cfg.get("monitors") if isinstance(bar_cfg, dict) else None
            if isinstance(pref_list, list) and pref_list:
                wanted = [str(x).strip() for x in pref_list if str(x).strip()]
                for w in wanted:
                    for m in monitors:
                        if str(m.get("name") or "") == w or str(m.get("description") or "") == w:
                            return str(m["name"])
        except (OSError, ValueError):
            pass

    # 2. Otherwise pick the primary monitor at origin (0, 0), or lowest Hyprland id
    for m in monitors:
        if int(m.get("x") or 0) == 0 and int(m.get("y") or 0) == 0:
            return str(m["name"])
    monitors.sort(key=lambda m: int(m.get("id") if m.get("id") is not None else 999))
    return str(monitors[0]["name"])


def validate_theme_id(raw_id: object, allowed_ids: set[str] | tuple[str, ...]) -> str:
    if isinstance(raw_id, str) and raw_id in allowed_ids:
        return raw_id
    return "default"


def normalize_hotkey(raw_value: object, strict: bool = False) -> str:
    if not isinstance(raw_value, str):
        if strict:
            raise RuntimeError("Invalid shortcut")
        return DEFAULT_HOTKEY
    parts = [p.strip() for p in raw_value.split("+") if p.strip()]
    if not parts:
        if strict:
            raise RuntimeError("Shortcut cannot be empty")
        return DEFAULT_HOTKEY
    mods = []
    key = ""
    for part in parts:
        upper = part.upper()
        if upper in ("SUPER", "META", "WIN", "MOD4"):
            if "SUPER" not in mods:
                mods.append("SUPER")
        elif upper in ("CTRL", "CONTROL"):
            if "CTRL" not in mods:
                mods.append("CTRL")
        elif upper in ("ALT", "MOD1"):
            if "ALT" not in mods:
                mods.append("ALT")
        elif upper in ("SHIFT", "SHIFT_L", "LSHIFT", "LEFTSHIFT"):
            if "SHIFT" not in mods:
                mods.append("SHIFT")
        else:
            if key != "":
                if strict:
                    raise RuntimeError("Shortcut may only include one main key")
                return DEFAULT_HOTKEY
            if not HOTKEY_KEY_RE.match(part):
                if strict:
                    raise RuntimeError(f"Unsupported key: {part}")
                return DEFAULT_HOTKEY
            key = part.upper() if len(part) == 1 else part
    if not key:
        if strict:
            raise RuntimeError("Shortcut must include a main key")
        return DEFAULT_HOTKEY
    ordered_mods = [m for m in ALLOWED_HOTKEY_MODS if m in mods]
    return " + ".join(ordered_mods + [key])


def _parse_hotkey_parts(combo: str) -> tuple[int, str]:
    clean_combo = normalize_hotkey(combo, strict=True)
    parts = [p.strip() for p in clean_combo.split("+") if p.strip()]
    mask = 0
    for mod in parts[:-1]:
        mask |= HOTKEY_MOD_MASKS.get(mod, 0)
    return mask, parts[-1]


def query_hypr_binds() -> list[dict] | None:
    """Return active Hyprland bindings from `hyprctl binds -j`, or None on failure (fail-closed)."""
    hyprctl = find_executable_path(("hyprctl",))
    if not hyprctl:
        return None
    try:
        raw = subprocess.check_output(
            [hyprctl, "binds", "-j"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=2,
        )
        parsed = json.loads(raw)
        if not isinstance(parsed, list):
            return None
        return [b for b in parsed if isinstance(b, dict)]
    except Exception:
        return None


def _is_plugin_owned_bind(bind: dict) -> bool:
    if not isinstance(bind, dict):
        return False
    desc = str(bind.get("description") or "").strip()
    if desc != HOTKEY_DESCRIPTION:
        return False
    disp = str(bind.get("dispatcher") or "").strip()
    arg = str(bind.get("arg") or "").strip()
    return disp == "HL.Dispatcher(exec_cmd)" or HOTKEY_TOGGLE_CMD in arg


def _describe_bind(bind: dict) -> str:
    desc = str(bind.get("description") or "").strip()
    if desc:
        return desc
    disp = str(bind.get("dispatcher") or "").strip()
    arg = str(bind.get("arg") or "").strip()
    if disp and arg:
        return f"{disp} ({arg})"
    return disp or "another action"


def find_hotkey_bindings(combo: str, binds: list[dict]) -> tuple[list[dict], list[dict]]:
    """Return (plugin_owned, foreign) global bindings matching `combo`."""
    target_mask, target_key = _parse_hotkey_parts(combo)
    target_key_lower = target_key.lower()
    owned: list[dict] = []
    foreign: list[dict] = []
    for b in binds:
        if b.get("mouse") is True:
            continue
        submap = str(b.get("submap") or "").strip()
        universal = b.get("submap_universal") in (True, "true", "True")
        if submap != "" and not universal:
            continue
        bkey = str(b.get("key") or "").strip()
        if not bkey or bkey.lower() != target_key_lower:
            continue
        try:
            bmask = int(b.get("modmask") or 0)
        except (TypeError, ValueError):
            continue
        if bmask != target_mask:
            continue
        if _is_plugin_owned_bind(b):
            owned.append(b)
        else:
            foreign.append(b)
    return owned, foreign


def _unbind_if_plugin_owned(combo: str, binds: list[dict]) -> bool:
    """Remove `combo` only if Hyprland's active binding on it is still exclusively owned by this plugin."""
    if not combo:
        return False
    owned, foreign = find_hotkey_bindings(combo, binds)
    if not owned or foreign:
        return False
    return _run_hypr_eval(f'hl.unbind("{combo}")')


def _run_hypr_eval(lua_code: str) -> bool:
    hyprctl = find_executable_path(("hyprctl",))
    if not hyprctl:
        return False
    try:
        res = subprocess.run(
            [hyprctl, "eval", lua_code],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=3,
            check=False,
        )
        return res.returncode == 0
    except OSError:
        return False


def apply_hypr_hotkey(enabled: bool, hotkey: str, prev_bound: str = "", strict: bool = False) -> str:
    """Apply or remove the plugin's runtime Hyprland keybinding without displacing other bindings."""
    clean_prev = normalize_hotkey(prev_bound, strict=False) if prev_bound else ""
    clean_new = normalize_hotkey(hotkey, strict=strict)
    binds = query_hypr_binds()
    if binds is None:
        if enabled and strict:
            raise RuntimeError("Unable to inspect active Hyprland bindings")
        return ""

    if not enabled:
        if clean_prev:
            _unbind_if_plugin_owned(clean_prev, binds)
        return ""

    owned_new, foreign_new = find_hotkey_bindings(clean_new, binds)
    if foreign_new:
        occupant = _describe_bind(foreign_new[0])
        raise HotkeyConflictError(f"Shortcut {clean_new} is already in use by {occupant}")

    if clean_prev and clean_prev != clean_new:
        _unbind_if_plugin_owned(clean_prev, binds)

    if owned_new:
        return clean_new

    lua = (
        f'hl.bind("{clean_new}", hl.dsp.exec_cmd("{HOTKEY_TOGGLE_CMD}"), '
        f'{{ description = "{HOTKEY_DESCRIPTION}" }})'
    )
    return clean_new if _run_hypr_eval(lua) else ""
PODCASTS_FILE = os.path.join(STATE_DIR, "cliamp-podcasts.json")
YT_PLAYLISTS_FILE = os.path.join(STATE_DIR, "cliamp-yt-playlists.json")
HIDDEN_FILE = os.path.join(STATE_DIR, "cliamp-hidden.json")
HIDDEN_PLAYLISTS_FILE = os.path.join(STATE_DIR, "cliamp-hidden-playlists.json")
PLAYLIST_SORT_FILE = os.path.join(STATE_DIR, "cliamp-playlist-sort.json")
PLAYLIST_ART_FILE = os.path.join(STATE_DIR, "cliamp-playlist-art.json")
CONTEXT_FILE = os.path.join(STATE_DIR, "cliamp-context.json")
VALID_PLAYLIST_SORT_MODES = {"default", "name_asc", "name_desc", "custom"}
YT_PROVIDERS = {"ytmusic", "yt", "youtube"}
NATIVE_WRITABLE_PROVIDERS = {"spotify", "navidrome", "local"}
LOCAL_YT_PREFIX = "local-yt:"
YT_ARTIST_PREFIX = "yt-artist:"
YT_ALBUM_PREFIX = "yt-album:"
SPOTIFY_PODCAST_PREFIX = "spotify-podcast:"
YT_PODCAST_PREFIX = "yt-podcast:"
DIGITS_RE = re.compile(r"^[0-9]{1,20}$")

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


def read_cliamp_config_dict():
    if not os.path.isfile(CLIAMP_CONFIG_FILE):
        return {}
    try:
        with open(CLIAMP_CONFIG_FILE, "rb") as fh:
            data = tomllib.load(fh)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def detect_installed_browsers():
    candidates = [
        ("brave", "Brave", ("brave", "brave-browser"), True),
        ("chromium", "Chromium", ("chromium", "chromium-browser"), True),
        ("chrome", "Chrome", ("google-chrome-stable", "google-chrome"), True),
        ("firefox", "Firefox", ("firefox",), False),
        ("vivaldi", "Vivaldi", ("vivaldi-stable", "vivaldi"), True),
        ("zen", "Zen", ("zen-browser", "zen"), False),
        ("librewolf", "LibreWolf", ("librewolf",), False),
        ("edge", "Edge", ("microsoft-edge-stable", "microsoft-edge"), True),
    ]
    has_keyring = bool(shutil.which("gnome-keyring-daemon"))
    default_hint = ""
    try:
        default_hint = subprocess.check_output(
            ["xdg-settings", "get", "default-web-browser"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=2,
        ).strip().lower()
    except Exception:
        pass
    if "omarchy-browser" in default_hint:
        # Resolve actual browser behind omarchy-launch-browser if configured
        for env_key in ("BROWSER",):
            if os.environ.get(env_key):
                default_hint += " " + os.environ[env_key].lower()

    found = []
    for bid, label, bins, is_chromium in candidates:
        if any(shutil.which(b) for b in bins):
            cookies_val = f"{bid}+gnomekeyring" if (is_chromium and has_keyring) else bid
            found.append({
                "id": bid,
                "label": label,
                "cookiesFrom": cookies_val,
                "isDefault": bid in default_hint,
            })
    if found and not any(b["isDefault"] for b in found):
        found[0]["isDefault"] = True
    found.sort(key=lambda b: (0 if b["isDefault"] else 1, b["label"]))
    return found


def is_cliamp_installed():
    return os.path.isfile(CLIAMP_BIN) or bool(shutil.which(CLIAMP_BIN))


def find_executable_path(names):
    extra_dirs = [
        os.path.join(HOME, ".local", "state", "omarchy", "agent-accounts", "bin"),
        os.path.join(HOME, ".local", "share", "mise", "shims"),
        os.path.join(HOME, ".local", "bin"),
        "/usr/local/bin",
        "/usr/bin",
    ]
    for name in names:
        hit = shutil.which(name)
        if hit:
            return hit
        for d in extra_dirs:
            cand = os.path.join(d, name)
            if os.path.isfile(cand) and os.access(cand, os.X_OK):
                return cand
    return ""


def detect_installed_agents():
    candidates = [
        ("claude", "Claude Code", ("claude",)),
        ("codex", "Codex", ("codex",)),
        ("agy", "Antigravity", ("agy",)),
        ("pi", "Pi", ("pi",)),
        ("opencode", "OpenCode", ("opencode",)),
        ("gemini", "Gemini CLI", ("gemini",)),
    ]
    found = []
    for aid, label, bins in candidates:
        path = find_executable_path(bins)
        if path:
            found.append({
                "id": aid,
                "label": label,
                "path": path,
            })
    return found


def build_agent_setup_prompt(service):
    s = str(service or "all").strip().lower()
    browsers = detect_installed_browsers()
    browser_hint = (
        f"Detected browser: {browsers[0]['label']} (cookies_from = \"{browsers[0]['cookiesFrom']}\")."
        if browsers
        else "Detect which browser is installed (Brave, Chromium, Chrome, or Firefox) and whether gnome-keyring-daemon is available."
    )
    if s == "spotify":
        return (
            "Help me set up and connect my Spotify account in Cliamp on Omarchy so it works in the Omarchy Cliamp bar plugin. "
            "Make this as easy as possible: show me clear click-by-click instructions AND automatically open each webpage in my browser with `xdg-open`!\n\n"
            "Please walk me through this step-by-step:\n"
            "1. Check if `cliamp` is installed (`which cliamp` or `~/.local/bin/cliamp`), and help me install it if missing. "
            "Inspect `~/.config/cliamp/config.toml` and `~/.config/cliamp/spotify_credentials.json` (never print any secrets, API keys, or tokens).\n"
            "2. Get my Spotify Client ID (if `[spotify] client_id` is not already configured):\n"
            "   - Automatically open the Spotify Developer Dashboard for me: `xdg-open \"https://developer.spotify.com/dashboard\"`\n"
            "   - Display these exact instructions so I can follow along:\n"
            "     • Sign into Spotify Developer Dashboard and click **Create app**\n"
            "     • App name: `cliamp` (any short description)\n"
            "     • Redirect URI (must match exactly): `http://127.0.0.1:19872/login`\n"
            "     • Under APIs/SDKs, check **Web API**, accept terms, and click **Save**\n"
            "     • Click **Settings**, copy the **Client ID**, and paste it here.\n"
            "3. Ask if I want the default **librespot** backend (simplest, works right away) OR **Spotify Soloist** (official binary with lossless audio + Spotify Connect):\n"
            "   - For **librespot** (default): save `[spotify]` (`enabled = true`, `client_id = \"...\"`, `bitrate = 320`) to `~/.config/cliamp/config.toml` with `0600` permissions (preserving all other sections).\n"
            "   - For **Soloist**: automatically open `xdg-open \"https://developer.spotify.com/dashboard/soloist\"`, show me how to generate/copy my Soloist API key, save `[spotify]` (`enabled = true`, `client_id = \"...\"`, `backend = \"soloist\"`, `soloist_api_key = \"...\"`), run `cliamp spotify soloist install`, then open `xdg-open \"https://open.spotify.com\"` and run `cliamp spotify soloist pair` so I can select `cliamp` in Spotify Connect.\n"
            "4. Run `cliamp setup spotify` (opening the Spotify login approval page in my browser if needed) so Cliamp saves my OAuth session.\n"
            "5. Restart `cliamp` (`cliamp remote call app.quit`) and verify `spotify` appears in `cliamp remote call provider.list` so the Omarchy Cliamp plugin immediately loads my playlists, search, and podcasts."
        )
    if s == "ytmusic":
        return (
            "Help me set up and connect my YouTube Music account in Cliamp on Omarchy so it works in the Omarchy Cliamp bar plugin. "
            "Show me clear step-by-step instructions AND automatically open the webpage in my browser with `xdg-open`!\n"
            f"{browser_hint}\n\n"
            "Please walk me through this step-by-step:\n"
            "1. Check if `cliamp` is installed and whether the `ytmusic` plugin is installed (`cliamp plugins list`), installing it if missing.\n"
            "2. Open YouTube Music in my browser (`xdg-open \"https://music.youtube.com\"`) and confirm I am signed in (or ask if I prefer Google OAuth via `cliamp setup ytmusic`).\n"
            "3. Configure `[ytmusic]` in `~/.config/cliamp/config.toml` (`enabled = true` and `cookies_from = \"<browser>+gnomekeyring\"` for Brave/Chromium/Chrome or `\"firefox\"` for Firefox), keeping `0600` file permissions and preserving other settings.\n"
            "4. Restart `cliamp` (`cliamp remote call app.quit`) and verify `ytmusic` shows up in `cliamp remote call provider.list` and loads my playlists."
        )
    if s == "navidrome":
        return (
            "Help me connect my Navidrome (Subsonic) server in Cliamp on Omarchy so it works in the Omarchy Cliamp bar plugin.\n"
            "Please walk me through this step-by-step:\n"
            "1. Check if `cliamp` is installed.\n"
            "2. Ask me for my Navidrome server URL, username, and password (never echo my password back).\n"
            "3. Test connectivity with the Subsonic `/rest/ping.view` endpoint, then save `[navidrome]` in `~/.config/cliamp/config.toml` with `0600` permissions.\n"
            "4. Restart `cliamp` and verify `navidrome` artists, albums, and playlists load cleanly."
        )
    return (
        "Help me set up and connect BOTH my Spotify and YouTube Music accounts in Cliamp on this fresh Omarchy install so they work seamlessly in the Omarchy Cliamp bar plugin. "
        "Show me clear click-by-click instructions AND automatically open each webpage in my browser with `xdg-open`!\n"
        f"{browser_hint}\n\n"
        "Please walk me through this step-by-step:\n"
        "1. Check if `cliamp` is installed (`which cliamp` or `~/.local/bin/cliamp`), and help me install it if missing.\n"
        "2. **Spotify:**\n"
        "   - Open `xdg-open \"https://developer.spotify.com/dashboard\"` and show me how to create an app named `cliamp` with exact Redirect URI `http://127.0.0.1:19872/login` and **Web API** checked, then copy the **Client ID**.\n"
        "   - Ask if I want default **librespot** or **Spotify Soloist** (if Soloist, also open `xdg-open \"https://developer.spotify.com/dashboard/soloist\"` for the API key and `xdg-open \"https://open.spotify.com\"` for `cliamp spotify soloist pair`).\n"
        "   - Save `[spotify]` in `~/.config/cliamp/config.toml` (`0600` permissions) and run `cliamp setup spotify` (never print secrets/tokens).\n"
        "3. **YouTube Music:**\n"
        "   - Verify the `ytmusic` plugin is installed in Cliamp, open `xdg-open \"https://music.youtube.com\"` to confirm I'm signed in, and configure `[ytmusic]` (`enabled = true` + `cookies_from`) in `~/.config/cliamp/config.toml` (`0600` permissions) — or run `cliamp setup ytmusic` if I prefer OAuth.\n"
        "4. Restart `cliamp` (`cliamp remote call app.quit`) and verify both `spotify` and `ytmusic` appear in `cliamp remote call provider.list`."
    )


def build_agent_prompts_map():
    return {
        "all": build_agent_setup_prompt("all"),
        "spotify": build_agent_setup_prompt("spotify"),
        "ytmusic": build_agent_setup_prompt("ytmusic"),
        "navidrome": build_agent_setup_prompt("navidrome"),
    }


def copy_to_clipboard(text):
    data = str(text or "").encode("utf-8")
    wl_copy = find_executable_path(("wl-copy",))
    if wl_copy:
        try:
            proc = subprocess.Popen(
                [wl_copy],
                stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            if proc.stdin:
                proc.stdin.write(data)
                proc.stdin.close()
            return True
        except OSError:
            pass
    for tool_cmd in (("xclip", "-selection", "clipboard"), ("xsel", "--clipboard", "--input")):
        exe = find_executable_path((tool_cmd[0],))
        if exe:
            try:
                subprocess.run([exe] + list(tool_cmd[1:]), input=data, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
                return True
            except Exception:
                pass
    return False


def copy_agent_prompt(service):
    s = str(service or "all").strip().lower()
    if s not in ("all", "spotify", "ytmusic", "navidrome"):
        raise RuntimeError(f"Unsupported prompt service: {service}")
    prompt = build_agent_setup_prompt(s)
    copied = copy_to_clipboard(prompt)
    if not copied:
        raise RuntimeError("Could not copy prompt to clipboard (wl-copy not found)")
    return {"ok": True, "service": s, "copied": True}


def launch_agent_setup(service, agent_id=""):
    s = str(service or "all").strip().lower()
    if s not in ("all", "spotify", "ytmusic", "navidrome"):
        raise RuntimeError(f"Unsupported setup service: {service}")
    prompt = build_agent_setup_prompt(s)
    copied = copy_to_clipboard(prompt)

    agents = detect_installed_agents()
    req_agent = str(agent_id or "").strip().lower()
    chosen = None
    if req_agent:
        if req_agent not in ("claude", "codex", "agy", "pi", "opencode", "gemini"):
            raise RuntimeError(f"Unsupported agent: {agent_id}")
        for a in agents:
            if a["id"] == req_agent:
                chosen = a
                break
        if chosen is None:
            raise RuntimeError(f"{req_agent} is not installed on this machine")
    elif agents:
        chosen = agents[0]

    if chosen is None:
        return {
            "ok": True,
            "service": s,
            "copiedOnly": True,
            "copied": copied,
            "agent": "",
            "agentLabel": "",
        }

    aid = chosen["id"]
    apath = chosen["path"]
    if aid == "agy":
        cmd_argv = [apath, "-i", prompt]
    elif aid == "gemini":
        cmd_argv = [apath, "-i", prompt]
    elif aid == "opencode":
        cmd_argv = [apath, "--prompt", prompt]
    else:
        # claude, codex, pi all accept initial interactive prompt as positional argument
        cmd_argv = [apath, prompt]

    title_map = {
        "all": "Agent-Assisted Setup (Spotify & YouTube)",
        "spotify": "Agent-Assisted Spotify Setup",
        "ytmusic": "Agent-Assisted YouTube Music Setup",
        "navidrome": "Agent-Assisted Navidrome Setup",
    }
    title = title_map.get(s, "Agent-Assisted Setup")

    tui_launcher = find_executable_path(("omarchy-launch-tui",))
    xdg_term = find_executable_path(("xdg-terminal-exec",))
    if tui_launcher:
        launcher = [tui_launcher, f"--title={title}"] + cmd_argv
    elif xdg_term:
        launcher = [xdg_term, "-e"] + cmd_argv
    else:
        return {
            "ok": True,
            "service": s,
            "copiedOnly": True,
            "copied": copied,
            "agent": aid,
            "agentLabel": chosen["label"],
        }

    subprocess.Popen(
        launcher,
        cwd=HOME,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {
        "ok": True,
        "service": s,
        "copiedOnly": False,
        "copied": copied,
        "agent": aid,
        "agentLabel": chosen["label"],
    }


def is_ytmusic_plugin_installed(live_ids=None):
    if live_ids and "ytmusic" in live_ids:
        return True
    pdir = os.path.join(HOME, ".config", "cliamp", "plugins")
    try:
        if os.path.isdir(pdir):
            for name in os.listdir(pdir):
                if "ytmusic" in name.lower():
                    return True
    except OSError:
        pass
    return False


def build_service_status(live_ids=None, cliamp_running=True):
    live_set = set(live_ids or [])
    cfg = read_cliamp_config_dict()

    # Spotify status
    sp = cfg.get("spotify") if isinstance(cfg.get("spotify"), dict) else {}
    sp_enabled = bool(sp.get("enabled", False))
    sp_has_auth = os.path.isfile(SPOTIFY_CREDS_FILE) or bool(sp.get("soloist_api_key"))
    sp_connected = (sp_has_auth or sp_enabled) and (("spotify" in live_set) if cliamp_running else sp_has_auth)
    sp_backend = clean(sp.get("backend") or "", 24).capitalize()
    sp_bitrate = sp.get("bitrate")
    if sp_connected:
        parts = [p for p in [sp_backend, f"{sp_bitrate} kbps" if sp_bitrate else ""] if p]
        sp_detail = " · ".join(parts) if parts else "Connected"
    else:
        sp_detail = "Not connected"

    # YouTube Music status
    yt = cfg.get("ytmusic") if isinstance(cfg.get("ytmusic"), dict) else {}
    yt_plugin = is_ytmusic_plugin_installed(live_set)
    yt_cookies = str(yt.get("cookies_from") or "").strip()
    yt_browser = yt_cookies.split("+")[0].strip().capitalize() if yt_cookies else ""
    yt_oauth = bool(yt.get("client_id"))
    yt_has_cfg = bool(yt.get("enabled", True)) and (bool(yt_cookies) or yt_oauth)
    yt_connected = yt_has_cfg and (("ytmusic" in live_set) if cliamp_running else yt_plugin)
    if yt_connected:
        yt_detail = f"{yt_browser} cookies" if yt_browser else "Google OAuth"
    elif not yt_plugin:
        yt_detail = "Plugin not installed"
    else:
        yt_detail = "Not signed in"

    # Navidrome status
    nav_cfg = load_navidrome_config()
    if nav_cfg:
        nav_url, nav_user, _ = nav_cfg
        host = urllib.parse.urlparse(nav_url).netloc or nav_url
        nav_connected = True
        nav_detail = f"{nav_user}@{host}"
    else:
        nav_url, nav_user = "", ""
        nav_connected = False
        nav_detail = "Not connected"

    return {
        "spotify": {
            "connected": sp_connected,
            "detail": sp_detail,
        },
        "ytmusic": {
            "connected": yt_connected,
            "pluginInstalled": yt_plugin,
            "cookiesFrom": yt_cookies,
            "browser": yt_browser,
            "detail": yt_detail,
        },
        "navidrome": {
            "connected": nav_connected,
            "url": nav_url,
            "user": nav_user,
            "detail": nav_detail,
        },
    }


def toml_format_value(val):
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, int):
        return str(val)
    return json.dumps(str(val))


def upsert_toml_section(path, section, updates):
    """Safely update or append [section] keys in a TOML file without disturbing other sections or comments."""
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    lines = []
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as fh:
            lines = fh.readlines()

    header_re = re.compile(r"^\s*\[([^\[\]]+)\]\s*(?:#.*)?$")
    sec_start = -1
    sec_end = len(lines)
    for i, line in enumerate(lines):
        m = header_re.match(line)
        if m:
            if sec_start != -1:
                sec_end = i
                break
            if m.group(1).strip() == section:
                sec_start = i

    remaining = dict(updates)
    if sec_start == -1:
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        if lines and lines[-1].strip() != "":
            lines.append("\n")
        lines.append(f"[{section}]\n")
        for k, v in remaining.items():
            lines.append(f"{k} = {toml_format_value(v)}\n")
    else:
        new_sec = [lines[sec_start]]
        for line in lines[sec_start + 1:sec_end]:
            replaced = False
            for k in list(remaining.keys()):
                if re.match(rf"^\s*{re.escape(k)}\s*=", line):
                    new_sec.append(f"{k} = {toml_format_value(remaining.pop(k))}\n")
                    replaced = True
                    break
            if not replaced:
                new_sec.append(line)
        # Insert any missing keys right before trailing blank lines of the section
        insert_at = len(new_sec)
        while insert_at > 1 and new_sec[insert_at - 1].strip() == "":
            insert_at -= 1
        extra = [f"{k} = {toml_format_value(v)}\n" for k, v in remaining.items()]
        new_sec[insert_at:insert_at] = extra
        lines[sec_start:sec_end] = new_sec

    atomic_write_text(path, "".join(lines), mode=0o600)


def clear_provider_caches(provider):
    for prefix in ("playlists", "artists", "albums"):
        cpath = os.path.join(CACHE_DIR, f"{prefix}-{provider}.json")
        try:
            if os.path.isfile(cpath):
                os.remove(cpath)
        except OSError:
            pass


def restart_cliamp_daemon():
    try:
        if os.path.exists(SOCK_PATH):
            remote_call("app.quit", {}, timeout=3)
            for _ in range(20):
                if not os.path.exists(SOCK_PATH):
                    break
                time.sleep(0.1)
    except Exception:
        pass
    ensure_running()


def connect_ytmusic_browser(cookies_from):
    cf = str(cookies_from or "").strip().lower()
    if not re.match(r"^[a-z0-9][a-z0-9_+.-]{1,40}$", cf):
        raise RuntimeError("Invalid browser cookie source")
    upsert_toml_section(CLIAMP_CONFIG_FILE, "ytmusic", {
        "enabled": True,
        "cookies_from": cf,
    })
    clear_provider_caches("ytmusic")
    restart_cliamp_daemon()
    snap = build_snapshot()
    snap["connectedService"] = "ytmusic"
    return snap


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, f"Unexpected redirect ({code})", headers, fp)


_NO_REDIRECT_OPENER = urllib.request.build_opener(_NoRedirectHandler)


def safe_url_error_reason(exc):
    """Extract a concise network error reason without ever leaking query strings or auth tokens."""
    if isinstance(exc, urllib.error.HTTPError):
        return f"HTTP {exc.code}"
    if isinstance(exc, urllib.error.URLError):
        reason = exc.reason
        return clean(str(reason or "connection error"), 80)
    return clean(type(exc).__name__, 80)


def connect_navidrome_account(url, user, password):
    raw_url = str(url or "").strip().rstrip("/")
    uname = str(user or "").strip()
    pwd = str(password or "")
    if not raw_url or len(raw_url) > 2048 or re.search(r"[\x00-\x1f\x7f]", raw_url):
        raise RuntimeError("Enter a valid server URL (e.g. https://music.example.com)")
    try:
        parsed = urllib.parse.urlsplit(raw_url)
        _ = parsed.port
    except ValueError as exc:
        raise RuntimeError("Enter a valid server URL (e.g. https://music.example.com)") from exc
    if (
        parsed.scheme not in ("http", "https")
        or not parsed.hostname
        or parsed.username
        or parsed.password
        or parsed.query
        or parsed.fragment
    ):
        raise RuntimeError("Enter a valid server URL (e.g. https://music.example.com)")
    if parsed.scheme == "http":
        host = parsed.hostname.lower().strip("[]")
        is_local = host == "localhost" or host.endswith(".localhost")
        if not is_local:
            try:
                ip = ipaddress.ip_address(host)
                is_local = ip.is_loopback or ip.is_private
            except ValueError:
                is_local = False
        if not is_local:
            raise RuntimeError("Use https:// for non-LAN Navidrome servers")
    if not uname:
        raise RuntimeError("Username cannot be empty")
    if not pwd:
        raise RuntimeError("Password cannot be empty")

    # Test credentials live with Subsonic ping.view BEFORE writing config.toml
    salt = secrets.token_hex(6)
    token = hashlib.md5((pwd + salt).encode("utf-8")).hexdigest()
    params = {
        "u": uname,
        "t": token,
        "s": salt,
        "v": "1.16.1",
        "c": "cliamp",
        "f": "json",
    }
    ping_url = f"{raw_url}/rest/ping.view?" + urllib.parse.urlencode(params)
    try:
        req = urllib.request.Request(ping_url, headers={"User-Agent": "omarchy-cliamp/1.2"})
        with _NO_REDIRECT_OPENER.open(req, timeout=8) as resp:
            raw = resp.read(32768).decode("utf-8", errors="replace")
        data = json.loads(raw)
        sub = data.get("subsonic-response") if isinstance(data, dict) else None
        if not isinstance(sub, dict) or sub.get("status") != "ok":
            err = sub.get("error") if isinstance(sub, dict) and isinstance(sub.get("error"), dict) else {}
            raise RuntimeError(clean(err.get("message") or "Authentication failed", 120))
    except RuntimeError:
        raise
    except Exception as exc:
        raise RuntimeError(f"Could not reach Navidrome server: {safe_url_error_reason(exc)}")

    upsert_toml_section(CLIAMP_CONFIG_FILE, "navidrome", {
        "url": raw_url,
        "user": uname,
        "password": pwd,
    })
    clear_provider_caches("navidrome")
    restart_cliamp_daemon()
    snap = build_snapshot()
    snap["connectedService"] = "navidrome"
    return snap


def launch_setup_wizard(target):
    allowed = {
        "spotify": ("Connect Spotify", [CLIAMP_BIN, "setup", "spotify"]),
        "spotify-pair": ("Pair Spotify Connect", [CLIAMP_BIN, "spotify", "soloist", "pair"]),
        "spotify-reset": ("Reset Spotify Login", [CLIAMP_BIN, "spotify", "reset"]),
        "ytmusic": ("Connect YouTube Music", [CLIAMP_BIN, "setup", "ytmusic"]),
        "navidrome": ("Connect Navidrome", [CLIAMP_BIN, "setup", "navidrome"]),
        "setup": ("Cliamp Setup", [CLIAMP_BIN, "setup"]),
    }
    t = str(target or "setup").strip().lower()
    if t not in allowed:
        raise RuntimeError(f"Unsupported setup target: {target}")
    title, cmd_argv = allowed[t]
    # Run setup command interactively, then restart cliamp daemon so changes apply immediately
    shell_cmd = (
        '"$@" ; rc=$?; echo ""; '
        'if [ "$rc" -eq 0 ]; then '
        'echo "Setup complete! Refreshing Cliamp..."; '
        '"$1" remote call app.quit >/dev/null 2>&1 || true; '
        'else echo "Setup exited with code $rc."; fi; '
        'printf "Press Enter to close..."; read -r _'
    )
    if shutil.which("omarchy-launch-tui"):
        launcher = ["omarchy-launch-tui", f"--title={title}", "sh", "-c", shell_cmd, "_"] + cmd_argv
    elif shutil.which("xdg-terminal-exec"):
        launcher = ["xdg-terminal-exec", "-e", "sh", "-c", shell_cmd, "_"] + cmd_argv
    else:
        raise RuntimeError("No terminal launcher found (omarchy-launch-tui / xdg-terminal-exec)")
    subprocess.Popen(
        launcher,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {"ok": True, "launched": t}


def open_service_login_page(service):
    urls = {
        "ytmusic": "https://music.youtube.com",
        "spotify": "https://open.spotify.com",
    }
    s = str(service or "").strip().lower()
    if s not in urls:
        raise RuntimeError(f"Unsupported login page: {service}")
    subprocess.Popen(
        ["xdg-open", urls[s]],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {"ok": True, "opened": urls[s]}


def fetch_available_providers_with_status(cliamp_running=True):
    live_ids = set()
    out = []
    seen = set()
    if cliamp_running:
        try:
            res = remote_call("provider.list", {}, timeout=4)
            raw = res.get("items") or []
            for item in raw[:64]:
                if not isinstance(item, dict):
                    continue
                pid = str(item.get("key") or item.get("id") or "").strip().lower()
                if not pid or pid in seen or not PROVIDER_RE.match(pid):
                    continue
                seen.add(pid)
                live_ids.add(pid)
                raw_name = clean(item.get("name") or pid, 40)
                label = FRIENDLY_LABELS.get(pid, raw_name or pid)
                out.append({
                    "id": pid,
                    "name": label,
                    "artists": bool(item.get("artists", False)),
                    "albums": bool(item.get("albums", False)),
                })
        except Exception:
            cliamp_running = False
            out = [dict(p) for p in FALLBACK_PROVIDERS]
            seen = {p["id"] for p in out}
    else:
        out = [dict(p) for p in FALLBACK_PROVIDERS]
        seen = {p["id"] for p in out}

    # Always expose connectable services (Spotify, Navidrome, YT Music) so fresh installs can sign in with 1 click
    for fallback in FALLBACK_PROVIDERS:
        if fallback["id"] not in seen:
            out.append(dict(fallback))
            seen.add(fallback["id"])

    status_map = build_service_status(live_ids, cliamp_running=cliamp_running)
    for p in out:
        pid = p["id"]
        if pid in status_map:
            p["connected"] = bool(status_map[pid].get("connected", False))
        else:
            p["connected"] = True
    return (out if out else list(FALLBACK_PROVIDERS)), live_ids, status_map


def fetch_available_providers(cliamp_running=True):
    avail, _, _ = fetch_available_providers_with_status(cliamp_running=cliamp_running)
    return avail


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
    atomic_write_json(SOURCES_FILE, {"sources": sources}, indent=2)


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
        atomic_write_json(QUICKPLAY_FILE, {"path": str(path)})
    except OSError:
        pass


def load_context_state():
    try:
        if not os.path.isfile(CONTEXT_FILE):
            return {"active": False, "contextId": "", "contextKeys": [], "explicitKeys": []}
        with open(CONTEXT_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if not isinstance(data, dict) or not data.get("active"):
            return {"active": False, "contextId": "", "contextKeys": [], "explicitKeys": []}
        return {
            "active": True,
            "contextId": str(data.get("contextId") or "")[:240],
            "contextKeys": [str(x)[:260] for x in (data.get("contextKeys") or [])[:500] if x],
            "explicitKeys": [str(x)[:260] for x in (data.get("explicitKeys") or [])[:500] if x],
        }
    except (OSError, ValueError):
        return {"active": False, "contextId": "", "contextKeys": [], "explicitKeys": []}


def save_context_state(ctx):
    try:
        atomic_write_json(CONTEXT_FILE, ctx)
    except OSError:
        pass


def clear_context_state():
    save_context_state({"active": False, "contextId": "", "contextKeys": [], "explicitKeys": []})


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
        atomic_write_json(VISUALIZER_FILE, {"visualizer": str(name)})
    except OSError:
        pass


def load_ui_prefs():
    prefs = {
        "popupScale": "",
        "showBarArt": None,
        "showBarVisualizer": True,
        "showPopupVisualizer": False,
        "scrollBarTitle": True,
        "barWidthPreset": "auto",
        "tabStyle": "icons",
        "theme": "default",
        "hotkeyEnabled": False,
        "hotkey": DEFAULT_HOTKEY,
        "boundHotkey": "",
    }
    if os.path.isfile(UI_PREFS_FILE):
        try:
            with open(UI_PREFS_FILE, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            if isinstance(data, dict):
                ps = str(data.get("popupScale") or "").strip().lower()
                if ps in VALID_POPUP_SCALES:
                    prefs["popupScale"] = ps
                if isinstance(data.get("showBarArt"), bool):
                    prefs["showBarArt"] = data["showBarArt"]
                if isinstance(data.get("showBarVisualizer"), bool):
                    prefs["showBarVisualizer"] = data["showBarVisualizer"]
                if isinstance(data.get("showPopupVisualizer"), bool):
                    prefs["showPopupVisualizer"] = data["showPopupVisualizer"]
                if isinstance(data.get("scrollBarTitle"), bool):
                    prefs["scrollBarTitle"] = data["scrollBarTitle"]
                bw = str(data.get("barWidthPreset") or "").strip().lower()
                if bw in VALID_BAR_WIDTH_PRESETS:
                    prefs["barWidthPreset"] = bw
                ts = str(data.get("tabStyle") or "").strip().lower()
                if ts in VALID_TAB_STYLES:
                    prefs["tabStyle"] = ts
                prefs["theme"] = validate_theme_id(data.get("theme"), ALLOWED_THEME_IDS)
                if isinstance(data.get("hotkeyEnabled"), bool):
                    prefs["hotkeyEnabled"] = data["hotkeyEnabled"]
                if isinstance(data.get("hotkey"), str) and data.get("hotkey").strip():
                    prefs["hotkey"] = normalize_hotkey(data.get("hotkey"), strict=False)
                if isinstance(data.get("boundHotkey"), str) and data.get("boundHotkey").strip():
                    prefs["boundHotkey"] = normalize_hotkey(data.get("boundHotkey"), strict=False)
        except (OSError, ValueError):
            pass
    return prefs


def parse_bool_arg(val):
    if isinstance(val, bool):
        return val
    s = str(val or "").strip().lower()
    if s in ("true", "1", "yes", "on"):
        return True
    if s in ("false", "0", "no", "off"):
        return False
    raise RuntimeError(f"Invalid boolean value: {val}")


def save_ui_pref(key, raw_value):
    k = str(key or "").strip()
    prefs = load_ui_prefs()
    if k == "popupScale":
        val = str(raw_value or "").strip().lower()
        if val not in VALID_POPUP_SCALES:
            raise RuntimeError(f"Invalid popupScale: {raw_value}")
        prefs["popupScale"] = val
    elif k in ("showBarArt", "showBarVisualizer", "showPopupVisualizer", "scrollBarTitle"):
        prefs[k] = parse_bool_arg(raw_value)
    elif k == "barWidthPreset":
        val = str(raw_value or "").strip().lower()
        if val not in VALID_BAR_WIDTH_PRESETS:
            raise RuntimeError(f"Invalid barWidthPreset: {raw_value}")
        prefs["barWidthPreset"] = val
    elif k == "tabStyle":
        val = str(raw_value or "").strip().lower()
        if val not in VALID_TAB_STYLES:
            raise RuntimeError(f"Invalid tabStyle: {raw_value}")
        prefs["tabStyle"] = val
    elif k == "theme":
        if not isinstance(raw_value, str) or raw_value not in ALLOWED_THEME_IDS:
            raise RuntimeError(f"Invalid theme: {raw_value}")
        prefs["theme"] = validate_theme_id(raw_value, ALLOWED_THEME_IDS)
    elif k == "hotkeyEnabled":
        enabled = parse_bool_arg(raw_value)
        prev_bound = prefs.get("boundHotkey", "")
        if enabled:
            try:
                bound = apply_hypr_hotkey(True, prefs["hotkey"], prev_bound, strict=True)
            except (HotkeyConflictError, RuntimeError) as exc:
                return {"ok": False, "error": str(exc), "uiPrefs": prefs, "popupScale": prefs["popupScale"]}
            if not bound:
                return {"ok": False, "error": f"Could not bind shortcut {prefs['hotkey']}", "uiPrefs": prefs, "popupScale": prefs["popupScale"]}
            prefs["hotkeyEnabled"] = True
            prefs["boundHotkey"] = bound
        else:
            prefs["hotkeyEnabled"] = False
            prefs["boundHotkey"] = apply_hypr_hotkey(False, prefs["hotkey"], prev_bound, strict=False)
    elif k == "hotkey":
        new_hk = normalize_hotkey(raw_value, strict=True)
        prev_bound = prefs.get("boundHotkey", "")
        binds = query_hypr_binds()
        if binds is not None:
            _owned, foreign = find_hotkey_bindings(new_hk, binds)
            if foreign:
                occupant = _describe_bind(foreign[0])
                return {
                    "ok": False,
                    "error": f"Shortcut {new_hk} is already in use by {occupant}",
                    "uiPrefs": prefs,
                    "popupScale": prefs["popupScale"],
                }
        if prefs.get("hotkeyEnabled"):
            try:
                bound = apply_hypr_hotkey(True, new_hk, prev_bound, strict=True)
            except (HotkeyConflictError, RuntimeError) as exc:
                return {"ok": False, "error": str(exc), "uiPrefs": prefs, "popupScale": prefs["popupScale"]}
            if not bound:
                return {"ok": False, "error": f"Could not bind shortcut {new_hk}", "uiPrefs": prefs, "popupScale": prefs["popupScale"]}
            prefs["hotkey"] = new_hk
            prefs["boundHotkey"] = bound
        else:
            prefs["hotkey"] = new_hk
    else:
        raise RuntimeError(f"Unsupported preference key: {key}")

    to_write = {pk: pv for pk, pv in prefs.items() if pv is not None and pv != ""}
    atomic_write_json(UI_PREFS_FILE, to_write, indent=2)
    return {"ok": True, "uiPrefs": prefs, "popupScale": prefs["popupScale"]}


def sync_saved_hotkey():
    prefs = load_ui_prefs()
    conflict = ""
    if prefs.get("hotkeyEnabled"):
        try:
            bound = apply_hypr_hotkey(True, prefs["hotkey"], prefs.get("boundHotkey", ""), strict=False)
            if bound != prefs.get("boundHotkey", ""):
                prefs["boundHotkey"] = bound
                to_write = {pk: pv for pk, pv in prefs.items() if pv is not None and pv != ""}
                atomic_write_json(UI_PREFS_FILE, to_write, indent=2)
        except HotkeyConflictError as exc:
            # Never replace a binding owned by Hyprland/user after reload; disable cleanly instead.
            conflict = str(exc)
            prefs["hotkeyEnabled"] = False
            prefs["boundHotkey"] = ""
            to_write = {pk: pv for pk, pv in prefs.items() if pv is not None and pv != ""}
            atomic_write_json(UI_PREFS_FILE, to_write, indent=2)
    out = {"ok": True, "uiPrefs": prefs, "mainMonitor": detect_main_monitor()}
    if conflict:
        out["hotkeyConflict"] = conflict
    return out


def load_popup_scale():
    return load_ui_prefs().get("popupScale", "")


def save_popup_scale(scale):
    return save_ui_pref("popupScale", scale)


def clear_all_caches():
    removed = 0
    if os.path.isdir(CACHE_DIR):
        for fname in os.listdir(CACHE_DIR):
            fpath = os.path.join(CACHE_DIR, fname)
            if os.path.isfile(fpath) and fname.endswith(".json"):
                try:
                    os.remove(fpath)
                    removed += 1
                except OSError:
                    pass
    if os.path.isfile(PLAYLIST_ART_FILE):
        try:
            os.remove(PLAYLIST_ART_FILE)
            removed += 1
        except OSError:
            pass
    try:
        removed += _art_cache().clear_art_cache()
    except Exception:
        pass
    return {"ok": True, "clearedFiles": removed}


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
    atomic_write_json(PODCASTS_FILE, {"items": items[:200]}, indent=2)


def public_podcast_items(saved):
    out = []
    for entry in saved:
        out.append({k: v for k, v in entry.items() if k != "raw"})
    # Organize saved podcasts alphabetically by creator/artist, then show name
    out.sort(key=lambda e: (
        str(e.get("sortArtist") or e.get("artist") or e.get("name") or "").lower(),
        str(e.get("name") or e.get("title") or "").lower(),
    ))
    return out


def add_saved_podcast(query, track_index):
    q = clean(query, 120)
    raw = load_search_raw_item("podcast", q, int(track_index))
    # Unified show card (Spotify Podcast show, YouTube Podcast creator, or RSS show)
    if raw.get("_podcastCard") and raw.get("id"):
        entry = {
            "kind": "album",
            "id": str(raw.get("id"))[:260],
            "name": clean(raw.get("name") or "", 100),
            "artist": clean(raw.get("artist") or "", 80),
            "sortArtist": clean(raw.get("sortArtist") or raw.get("artist") or raw.get("name") or "", 80),
            "year": 0,
            "count": int(raw.get("count")) if isinstance(raw.get("count"), (int, float)) else -1,
            "artUrl": clean_art_url(raw.get("artUrl") or ""),
            "provider": "podcast",
            "source": str(raw.get("source") or "podcast"),
        }
        title = entry["name"]
    else:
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
                "artist": f"{artist} · RSS" if artist else "RSS Podcast",
                "sortArtist": artist or title,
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
                "sortArtist": artist or album or title,
                "album": album,
                "artUrl": art_url,
                "duration": fmt_dur(raw.get("duration") or raw.get("duration_secs")),
                "provider": "spotify" if is_spotify_ep else "podcast",
                "source": "spotify" if is_spotify_ep else "podcast",
                "raw": strip_track_index(raw),
            }

    saved = load_saved_podcasts()
    if not any(x.get("id") == entry["id"] for x in saved):
        saved.append(entry)
        save_saved_podcasts(saved)
        prepend_custom_playlist_id("podcast", entry["id"])
    sorted_items, sort_mode, has_custom = apply_playlist_sort("podcast", public_podcast_items(saved))
    return {
        "ok": True,
        "provider": "podcast",
        "playlists": sorted_items,
        "sortMode": sort_mode,
        "hasCustomOrder": has_custom,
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
    sorted_items, sort_mode, has_custom = apply_playlist_sort("podcast", public_podcast_items(kept))
    return {
        "ok": True,
        "provider": "podcast",
        "playlists": sorted_items,
        "sortMode": sort_mode,
        "hasCustomOrder": has_custom,
        "removedTitle": removed_title,
        "podcastId": pid,
    }


def find_saved_podcast_raw(podcast_id):
    pid = str(podcast_id or "").strip()
    for entry in load_saved_podcasts():
        if str(entry.get("id") or "") == pid and isinstance(entry.get("raw"), dict):
            return entry["raw"]
    raise RuntimeError("Saved podcast episode not found")


def load_yt_playlists():
    if not os.path.isfile(YT_PLAYLISTS_FILE):
        return []
    try:
        with open(YT_PLAYLISTS_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        raw = data.get("playlists") if isinstance(data, dict) else data
        if not isinstance(raw, list):
            return []
        out = []
        seen = set()
        for pl in raw[:100]:
            if not isinstance(pl, dict):
                continue
            pid = str(pl.get("id") or "").strip()
            name = clean(pl.get("name") or "", 90)
            if not pid.startswith(LOCAL_YT_PREFIX) or not name or pid in seen:
                continue
            seen.add(pid)
            tracks = [t for t in (pl.get("tracks") or [])[:500] if isinstance(t, dict)]
            out.append({"id": pid, "name": name, "tracks": tracks})
        return out
    except (OSError, ValueError):
        return []


def save_yt_playlists(playlists):
    atomic_write_json(YT_PLAYLISTS_FILE, {"playlists": playlists[:100]}, indent=2)


def find_yt_playlist(playlist_id):
    pid = str(playlist_id or "").strip()
    for pl in load_yt_playlists():
        if pl["id"] == pid:
            return pl
    raise RuntimeError("Playlist not found")


def canonical_track_key(raw_track, norm_track=None):
    path = str((raw_track or {}).get("path") or "").strip()
    if path:
        if "/rest/stream" in path:
            try:
                qs = urllib.parse.parse_qs(urllib.parse.urlparse(path).query)
                tid = (qs.get("id") or [""])[0].strip()
                if tid:
                    return f"navidrome:{tid[:160]}"
            except Exception:
                pass
        ym = YT_ID_RE.search(path)
        if ym:
            return f"yt:{ym.group(1)}"
        if path.startswith("spotify:"):
            return path[:200]
        return path[:260]
    src = norm_track or raw_track or {}
    t = str(src.get("title") or src.get("name") or "").strip().lower()
    a = str(src.get("artist") or "").strip().lower()
    return f"{t}|{a}"[:240]


def title_artist_key(raw_track, norm_track=None):
    src = norm_track or raw_track or {}
    t = str(src.get("title") or src.get("name") or "").strip().lower()
    a = str(src.get("artist") or "").strip().lower()
    return f"{t}|{a}"[:240] if t else ""


def load_playlist_art_map():
    if not os.path.isfile(PLAYLIST_ART_FILE):
        return {}
    try:
        with open(PLAYLIST_ART_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def save_playlist_art_map(amap):
    atomic_write_json(PLAYLIST_ART_FILE, amap, indent=2)


def fetch_history_play_counts():
    by_key = {}
    by_ta = {}
    try:
        res = remote_call("history.list", {"limit": 500}, timeout=4)
        for entry in (res.get("items") or []):
            tr = entry.get("track") if isinstance(entry, dict) else None
            if not isinstance(tr, dict):
                continue
            ck = canonical_track_key(tr)
            if ck:
                by_key[ck] = by_key.get(ck, 0) + 1
            ta = title_artist_key(tr)
            if ta:
                by_ta[ta] = by_ta.get(ta, 0) + 1
    except Exception:
        pass
    return by_key, by_ta


def track_art_from_raw(raw_t, norm_t=None):
    if norm_t and norm_t.get("artUrl"):
        return clean_art_url(norm_t.get("artUrl"))
    if isinstance(raw_t, dict):
        return clean_art_url(raw_t.get("album_art_url") or raw_t.get("cover_art_url") or "") or youtube_thumb_url(raw_t.get("path"))
    return ""


def compute_top_art_record(rec, raw_tracks, norm_tracks=None, hist_pair=None):
    rec = rec if isinstance(rec, dict) else {}
    saved_counts = rec.get("counts") if isinstance(rec.get("counts"), dict) else {}

    if hist_pair is None:
        hist_pair = fetch_history_play_counts()
    hist_by_key, hist_by_ta = hist_pair

    raw_list = [t for t in (raw_tracks or [])[:200] if isinstance(t, dict)]
    norm_list = norm_tracks if isinstance(norm_tracks, list) else []

    art_plays = {}
    art_freq = {}
    first_art = ""
    for i, raw_t in enumerate(raw_list):
        norm_t = norm_list[i] if i < len(norm_list) and isinstance(norm_list[i], dict) else None
        art = track_art_from_raw(raw_t, norm_t)
        if not art:
            continue
        if not first_art:
            first_art = art
        art_freq[art] = art_freq.get(art, 0) + 1
        ck = canonical_track_key(raw_t, norm_t)
        ta = title_artist_key(raw_t, norm_t)
        local_cnt = 0
        if ck in saved_counts and isinstance(saved_counts[ck], dict):
            local_cnt = int(saved_counts[ck].get("count") or 0)
        hist_cnt = hist_by_key.get(ck, 0)
        if hist_cnt == 0 and ta:
            hist_cnt = hist_by_ta.get(ta, 0)
        total = max(local_cnt, hist_cnt) if (local_cnt > 0 and hist_cnt > 0) else (local_cnt + hist_cnt)
        if total > 0:
            art_plays[art] = art_plays.get(art, 0) + total

    top_played_art = ""
    if art_plays:
        top_played_art = max(art_plays.items(), key=lambda kv: (kv[1], art_freq.get(kv[0], 0)))[0]

    fallback_art = ""
    if art_freq:
        fallback_art = max(art_freq.items(), key=lambda kv: (kv[1], 1 if kv[0] == first_art else 0))[0]

    new_rec = {
        "artUrl": top_played_art,
        "fallbackArtUrl": fallback_art,
        "probed": True,
        "counts": saved_counts,
    }
    return new_rec, (top_played_art or fallback_art)


def compute_playlist_top_art(provider, playlist_id, raw_tracks, norm_tracks=None, hist_pair=None):
    pkey = playlist_hidden_key(provider, playlist_id)
    amap = load_playlist_art_map()
    rec = amap.get(pkey) if isinstance(amap.get(pkey), dict) else {}
    new_rec, best_art = compute_top_art_record(rec, raw_tracks, norm_tracks, hist_pair=hist_pair)
    if (
        rec.get("artUrl") != new_rec["artUrl"]
        or rec.get("fallbackArtUrl") != new_rec["fallbackArtUrl"]
        or not rec.get("probed")
    ):
        amap[pkey] = new_rec
        save_playlist_art_map(amap)
    return best_art


def record_playlist_play(provider, playlist_id, raw_track):
    if not isinstance(raw_track, dict):
        return ""
    try:
        provider = validate_provider(provider)
    except Exception:
        return ""
    pid = str(playlist_id or "").strip()[:200]
    if not pid:
        return ""
    ck = canonical_track_key(raw_track)
    art = track_art_from_raw(raw_track)
    if not ck:
        return ""

    pkey = playlist_hidden_key(provider, pid)
    amap = load_playlist_art_map()
    rec = amap.get(pkey) if isinstance(amap.get(pkey), dict) else {}
    counts = rec.get("counts") if isinstance(rec.get("counts"), dict) else {}
    cur = counts.get(ck) if isinstance(counts.get(ck), dict) else {"count": 0, "artUrl": ""}
    cur_cnt = int(cur.get("count") or 0) + 1
    cur_art = art or clean_art_url(cur.get("artUrl") or "")
    counts[ck] = {"count": cur_cnt, "artUrl": cur_art}
    if len(counts) > 200:
        top_keys = sorted(counts.keys(), key=lambda k: int((counts[k] or {}).get("count") or 0), reverse=True)[:200]
        counts = {k: counts[k] for k in top_keys}

    # Aggregate plays by album art URL so the playlist cover reflects its most-played album/song
    art_totals = {}
    for entry in counts.values():
        if not isinstance(entry, dict):
            continue
        u = clean_art_url(entry.get("artUrl") or "")
        c = int(entry.get("count") or 0)
        if u and c > 0:
            art_totals[u] = art_totals.get(u, 0) + c
    top_art = max(art_totals.items(), key=lambda kv: kv[1])[0] if art_totals else cur_art
    rec["counts"] = counts
    if top_art:
        rec["artUrl"] = top_art
    amap[pkey] = rec
    save_playlist_art_map(amap)
    return top_art


def apply_playlist_most_played_art(provider, items):
    amap = load_playlist_art_map()
    missing_for_probe = []
    unprobed_count = 0
    out = []
    for item in items:
        copy = dict(item)
        pid = str(copy.get("id") or "")
        pkey = playlist_hidden_key(provider, pid)
        rec = amap.get(pkey) if isinstance(amap.get(pkey), dict) else {}
        top_art = clean_art_url(rec.get("artUrl") or "")
        fb_art = clean_art_url(rec.get("fallbackArtUrl") or "")
        if top_art:
            copy["artUrl"] = top_art
        elif not copy.get("artUrl") and fb_art:
            copy["artUrl"] = fb_art
        elif not copy.get("artUrl") and not rec.get("probed") and int(copy.get("count") if copy.get("count") is not None else -1) != 0 and not pid.startswith(LOCAL_YT_PREFIX):
            if provider in ("navidrome", "local"):
                missing_for_probe.append((len(out), pid))
            elif provider in ("spotify", "ytmusic", "yt", "youtube"):
                unprobed_count += 1
        out.append(copy)

    # Lazily populate artwork for Navidrome/Local playlists right away (local/LAN is instant)
    if missing_for_probe:
        hist_pair = fetch_history_play_counts()
        for idx_out, pid in missing_for_probe[:6]:
            try:
                res = remote_call("provider.tracks", {"provider": provider, "playlist": pid, "limit": 100}, timeout=8)
                raw_t = res.get("items") or res.get("tracks") or []
                art = compute_playlist_top_art(provider, pid, raw_t, None, hist_pair=hist_pair)
                if art:
                    out[idx_out]["artUrl"] = art
            except Exception:
                pass
        if len(missing_for_probe) > 6:
            unprobed_count += len(missing_for_probe) - 6
    return out, (unprobed_count > 0)


def hydrate_playlist_art(provider, batch_limit=12):
    provider = validate_provider(provider)
    batch_limit = max(1, min(25, int(batch_limit or 12)))
    if provider == "podcast":
        return {"ok": True, "provider": provider, "artMap": {}, "remaining": 0}

    # Read current playlist list (uses cache when fresh so this is instant)
    pl_payload = fetch_playlists(provider, refresh=False)
    items = pl_payload.get("playlists") or []
    amap = load_playlist_art_map()
    candidates = []
    for p in items:
        if not isinstance(p, dict):
            continue
        pid = str(p.get("id") or "")
        if not pid or pid.startswith(LOCAL_YT_PREFIX):
            continue
        if int(p.get("count") if p.get("count") is not None else -1) == 0:
            continue
        pkey = playlist_hidden_key(provider, pid)
        rec = amap.get(pkey) if isinstance(amap.get(pkey), dict) else {}
        if rec.get("probed") or p.get("artUrl"):
            continue
        candidates.append(pid)

    if not candidates:
        return {"ok": True, "provider": provider, "artMap": {}, "remaining": 0}

    batch = candidates[:batch_limit]
    remaining = max(0, len(candidates) - len(batch))
    ensure_running()
    hist_pair = fetch_history_play_counts()

    def probe_one(pid):
        try:
            res = remote_call("provider.tracks", {"provider": provider, "playlist": pid, "limit": 50}, timeout=12)
            raw_t = res.get("items") or res.get("tracks") or []
            return pid, raw_t, True
        except Exception:
            return pid, [], False

    art_updates = {}
    changed = False
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for pid, raw_t, ok_fetch in pool.map(probe_one, batch):
            if not ok_fetch:
                continue
            pkey = playlist_hidden_key(provider, pid)
            rec = amap.get(pkey) if isinstance(amap.get(pkey), dict) else {}
            new_rec, best_art = compute_top_art_record(rec, raw_t, None, hist_pair=hist_pair)
            amap[pkey] = new_rec
            changed = True
            if best_art:
                art_updates[pid] = best_art

    if changed:
        save_playlist_art_map(amap)

    return {
        "ok": True,
        "provider": provider,
        "artMap": art_updates,
        "remaining": remaining,
    }


def public_yt_playlists(provider):
    out = []
    hist_pair = None
    for pl in load_yt_playlists():
        art = ""
        if pl["tracks"]:
            if hist_pair is None:
                hist_pair = fetch_history_play_counts()
            art = compute_playlist_top_art(provider, pl["id"], pl["tracks"], None, hist_pair=hist_pair)
        out.append({
            "id": pl["id"],
            "name": pl["name"],
            "provider": provider,
            "count": len(pl["tracks"]),
            "artUrl": art,
            "writable": True,
            "canDelete": True,
            "canRemoveTrack": True,
        })
    return out


def load_hidden_map():
    if not os.path.isfile(HIDDEN_FILE):
        return {}
    try:
        with open(HIDDEN_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if not isinstance(data, dict):
            return {}
        out = {}
        for k, v in data.items():
            if isinstance(k, str) and isinstance(v, list):
                out[k] = [str(x) for x in v[:500] if x]
        return out
    except (OSError, ValueError):
        return {}


def save_hidden_map(hmap):
    atomic_write_json(HIDDEN_FILE, hmap, indent=2)


def playlist_hidden_key(provider, playlist_id):
    return f"{validate_provider(provider)}:{str(playlist_id)[:200]}"


def track_identity_key(raw_track, norm_track):
    if isinstance(raw_track, dict):
        p = str(raw_track.get("path") or "").strip()
        if p:
            return p[:320]
    t = str((norm_track or {}).get("title") or "").strip().lower()
    a = str((norm_track or {}).get("artist") or "").strip().lower()
    return f"{t}|{a}"[:240]


def get_hidden_set(provider, playlist_id):
    hmap = load_hidden_map()
    return set(hmap.get(playlist_hidden_key(provider, playlist_id)) or [])


def hide_playlist_track(provider, playlist_id, track_key):
    key = str(track_key or "").strip()
    if not key:
        raise RuntimeError("Missing track key")
    pkey = playlist_hidden_key(provider, playlist_id)
    hmap = load_hidden_map()
    cur = hmap.get(pkey) or []
    if key not in cur:
        cur.append(key)
        hmap[pkey] = cur
        save_hidden_map(hmap)
    return fetch_tracks(provider, playlist_id)


def unhide_playlist_track(provider, playlist_id, track_key):
    key = str(track_key or "").strip()
    pkey = playlist_hidden_key(provider, playlist_id)
    hmap = load_hidden_map()
    cur = [x for x in (hmap.get(pkey) or []) if x != key]
    if cur:
        hmap[pkey] = cur
    elif pkey in hmap:
        del hmap[pkey]
    save_hidden_map(hmap)
    return fetch_tracks(provider, playlist_id)


def unhide_all_playlist_tracks(provider, playlist_id):
    pkey = playlist_hidden_key(provider, playlist_id)
    hmap = load_hidden_map()
    if pkey in hmap:
        del hmap[pkey]
        save_hidden_map(hmap)
    return fetch_tracks(provider, playlist_id)


def load_playlist_sort_map():
    try:
        if not os.path.isfile(PLAYLIST_SORT_FILE):
            return {}
        with open(PLAYLIST_SORT_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if not isinstance(data, dict):
            return {}
        out = {}
        for k, v in data.items():
            if not isinstance(k, str) or not isinstance(v, dict):
                continue
            mode = str(v.get("mode") or "default").strip().lower()
            if mode not in VALID_PLAYLIST_SORT_MODES:
                mode = "default"
            raw_order = v.get("order") if isinstance(v.get("order"), list) else []
            order = []
            seen = set()
            for item in raw_order[:500]:
                sid = str(item or "").strip()[:200]
                if sid and sid not in seen:
                    order.append(sid)
                    seen.add(sid)
            out[k] = {"mode": mode, "order": order}
        return out
    except (OSError, ValueError):
        return {}


def save_playlist_sort_map(smap):
    atomic_write_json(PLAYLIST_SORT_FILE, smap, indent=2)


def apply_playlist_sort(provider, items):
    smap = load_playlist_sort_map()
    entry = smap.get(provider) or {}
    mode = str(entry.get("mode") or "default")
    if mode not in VALID_PLAYLIST_SORT_MODES:
        mode = "default"
    order = entry.get("order") or []
    has_custom = len(order) > 0
    if mode == "custom" and not has_custom:
        mode = "default"

    out = list(items)
    if mode == "name_asc":
        out.sort(key=lambda p: (str(p.get("name") or p.get("title") or "").lower(), str(p.get("id") or "")))
    elif mode == "name_desc":
        out.sort(key=lambda p: (str(p.get("name") or p.get("title") or "").lower(), str(p.get("id") or "")), reverse=True)
    elif mode == "custom" and order:
        rank = {pid: idx for idx, pid in enumerate(order)}
        fallback = len(order)
        out.sort(key=lambda p: (rank.get(str(p.get("id") or ""), fallback),))
    return out, mode, has_custom


def prepend_custom_playlist_id(provider, pid):
    pid = str(pid or "").strip()[:200]
    if not pid:
        return
    smap = load_playlist_sort_map()
    entry = smap.get(provider)
    if not entry or not entry.get("order"):
        return
    order = [x for x in entry["order"] if x != pid]
    order.insert(0, pid)
    entry["order"] = order[:500]
    smap[provider] = entry
    save_playlist_sort_map(smap)


def set_playlist_sort_mode(provider, mode):
    provider = validate_provider(provider)
    m = str(mode or "default").strip().lower()
    if m not in VALID_PLAYLIST_SORT_MODES:
        raise RuntimeError(f"Unsupported sort mode: {mode}")
    smap = load_playlist_sort_map()
    entry = smap.get(provider) or {"mode": "default", "order": []}
    if m == "custom" and not entry.get("order"):
        m = "default"
    entry["mode"] = m
    smap[provider] = entry
    save_playlist_sort_map(smap)
    return fetch_playlists(provider, refresh=False)


def set_playlist_custom_order(provider, ordered_ids):
    provider = validate_provider(provider)
    order = []
    seen = set()
    for item in (ordered_ids or [])[:500]:
        sid = str(item or "").strip()[:200]
        if sid and sid not in seen:
            order.append(sid)
            seen.add(sid)
    smap = load_playlist_sort_map()
    smap[provider] = {"mode": "custom" if order else "default", "order": order}
    save_playlist_sort_map(smap)
    return fetch_playlists(provider, refresh=False)


def reset_playlist_custom_order(provider):
    provider = validate_provider(provider)
    smap = load_playlist_sort_map()
    if provider in smap:
        del smap[provider]
        save_playlist_sort_map(smap)
    return fetch_playlists(provider, refresh=False)


def load_hidden_playlists_map():
    if not os.path.isfile(HIDDEN_PLAYLISTS_FILE):
        return {}
    try:
        with open(HIDDEN_PLAYLISTS_FILE, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if not isinstance(data, dict):
            return {}
        out = {}
        for k, v in data.items():
            if isinstance(k, str) and isinstance(v, list):
                out[k] = [str(x)[:200] for x in v[:500] if x]
        return out
    except (OSError, ValueError):
        return {}


def save_hidden_playlists_map(hmap):
    atomic_write_json(HIDDEN_PLAYLISTS_FILE, hmap, indent=2)


def annotate_playlists_hidden(provider, items):
    hidden_set = set(load_hidden_playlists_map().get(provider) or [])
    out = []
    hidden_count = 0
    for item in items:
        copy = dict(item)
        is_hidden = str(copy.get("id") or "") in hidden_set
        copy["hidden"] = is_hidden
        if is_hidden:
            hidden_count += 1
        out.append(copy)
    return out, hidden_count


def hide_playlist(provider, playlist_id):
    provider = validate_provider(provider)
    pid = str(playlist_id or "").strip()[:200]
    if not pid:
        raise RuntimeError("Missing playlist id")
    hmap = load_hidden_playlists_map()
    cur = hmap.get(provider) or []
    if pid not in cur:
        cur.append(pid)
        hmap[provider] = cur
        save_hidden_playlists_map(hmap)
    return fetch_playlists(provider, refresh=False)


def unhide_playlist(provider, playlist_id):
    provider = validate_provider(provider)
    pid = str(playlist_id or "").strip()[:200]
    hmap = load_hidden_playlists_map()
    cur = [x for x in (hmap.get(provider) or []) if x != pid]
    if cur:
        hmap[provider] = cur
    elif provider in hmap:
        del hmap[provider]
    save_hidden_playlists_map(hmap)
    return fetch_playlists(provider, refresh=False)


def unhide_all_playlists(provider):
    provider = validate_provider(provider)
    hmap = load_hidden_playlists_map()
    if provider in hmap:
        del hmap[provider]
        save_hidden_playlists_map(hmap)
    return fetch_playlists(provider, refresh=False)


def load_navidrome_config():
    if not os.path.isfile(CLIAMP_CONFIG_FILE):
        return None
    try:
        with open(CLIAMP_CONFIG_FILE, "rb") as fh:
            data = tomllib.load(fh)
        nav = data.get("navidrome")
        if not isinstance(nav, dict):
            return None
        raw_url = str(nav.get("url") or "").strip().rstrip("/")
        user = str(nav.get("user") or "").strip()
        password = str(nav.get("password") or "")
        parsed = urllib.parse.urlparse(raw_url)
        if parsed.scheme not in ("http", "https") or not parsed.netloc or not user or not password:
            return None
        return raw_url, user, password
    except (OSError, ValueError):
        return None


def navidrome_subsonic_call(endpoint, extra_params):
    cfg = load_navidrome_config()
    if not cfg:
        raise RuntimeError("Navidrome credentials not configured in cliamp")
    base_url, user, password = cfg
    salt = secrets.token_hex(6)
    token = hashlib.md5((password + salt).encode("utf-8")).hexdigest()
    params = {
        "u": user,
        "t": token,
        "s": salt,
        "v": "1.16.1",
        "c": "cliamp",
        "f": "json",
    }
    params.update(extra_params or {})
    url = f"{base_url}/rest/{endpoint}.view?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": "omarchy-cliamp/1.3"})
    try:
        with _NO_REDIRECT_OPENER.open(req, timeout=10) as resp:
            raw = resp.read(1048576).decode("utf-8", errors="replace")
    except Exception as exc:
        raise RuntimeError(f"Navidrome request failed: {safe_url_error_reason(exc)}") from None
    data = json.loads(raw)
    sub = data.get("subsonic-response") if isinstance(data, dict) else None
    if not isinstance(sub, dict) or sub.get("status") != "ok":
        err = sub.get("error") if isinstance(sub, dict) and isinstance(sub.get("error"), dict) else {}
        raise RuntimeError(clean(err.get("message") or "Navidrome request failed", 140))
    return sub


def is_playlist_deletable(provider, pid, section=""):
    if str(pid).startswith(LOCAL_YT_PREFIX):
        return True
    if provider == "local":
        return pid not in ("Favorites", "Recently Played") and section != "Favorites"
    if provider == "navidrome":
        return load_navidrome_config() is not None
    return False


def is_playlist_track_removable(provider, pid, section=""):
    if str(pid).startswith(LOCAL_YT_PREFIX):
        return True
    if provider == "local":
        return pid not in ("Favorites", "Recently Played") and section != "Favorites"
    return False


def is_playlist_writable(provider, pid, section=""):
    if str(pid).startswith(LOCAL_YT_PREFIX):
        return True
    if provider == "spotify":
        return pid != "YOUR MUSIC" and not str(pid).startswith("spotify:album:") and section in ("Your playlists", "")
    if provider == "navidrome":
        return True
    if provider == "local":
        return pid not in ("Favorites", "Recently Played") and section != "Favorites"
    return False


def create_playlist(provider, name):
    provider = validate_provider(provider)
    pname = clean(name, 80)
    if not pname:
        raise RuntimeError("Playlist name cannot be empty")
    if provider in YT_PROVIDERS:
        pls = load_yt_playlists()
        pid = LOCAL_YT_PREFIX + uuid.uuid4().hex[:12]
        pls.insert(0, {"id": pid, "name": pname, "tracks": []})
        save_yt_playlists(pls)
        prepend_custom_playlist_id(provider, pid)
        payload = fetch_playlists(provider, refresh=False)
        payload["createdName"] = pname
        payload["createdId"] = pid
        return payload
    if provider in NATIVE_WRITABLE_PROVIDERS:
        ensure_running()
        res = remote_call("playlist.create", {"provider": provider, "name": pname}, timeout=15)
        created_id = str(res.get("id") or res.get("playlist") or "")
        prepend_custom_playlist_id(provider, created_id)
        payload = fetch_playlists(provider, refresh=True)
        payload["createdName"] = pname
        payload["createdId"] = created_id
        return payload
    raise RuntimeError(f"Creating playlists is not supported on {provider}")


def delete_playlist(provider, playlist_id):
    provider = validate_provider(provider)
    pid = str(playlist_id or "").strip()
    if not pid:
        raise RuntimeError("Missing playlist id")
    if pid.startswith(LOCAL_YT_PREFIX):
        pls = load_yt_playlists()
        deleted_name = ""
        kept = []
        for pl in pls:
            if pl["id"] == pid:
                deleted_name = pl["name"]
            else:
                kept.append(pl)
        save_yt_playlists(kept)
        payload = fetch_playlists(provider, refresh=False)
        payload["deletedName"] = deleted_name
        return payload
    if provider == "navidrome":
        navidrome_subsonic_call("deletePlaylist", {"id": pid})
        smap = load_playlist_sort_map()
        if "navidrome" in smap and isinstance(smap["navidrome"].get("order"), list):
            smap["navidrome"]["order"] = [x for x in smap["navidrome"]["order"] if x != pid]
            save_playlist_sort_map(smap)
        payload = fetch_playlists("navidrome", refresh=True)
        payload["deletedName"] = ""
        return payload
    if provider in NATIVE_WRITABLE_PROVIDERS:
        ensure_running()
        remote_call("playlist.delete", {"provider": provider, "playlist": pid}, timeout=15)
        payload = fetch_playlists(provider, refresh=True)
        payload["deletedName"] = ""
        return payload
    raise RuntimeError(f"Deleting playlists is not supported on {provider}")


def resolve_source_track(source_kind, source_provider, source_ref, track_index):
    idx = int(track_index)
    if source_kind == "search":
        return load_search_raw_item(validate_provider(source_provider), clean(source_ref, 120), idx)
    if source_kind == "playlist":
        if str(source_ref).startswith(LOCAL_YT_PREFIX):
            pl = find_yt_playlist(source_ref)
            if 0 <= idx < len(pl["tracks"]):
                return pl["tracks"][idx]
            raise RuntimeError("Track not found")
        return fetch_raw_track("provider.tracks", {"provider": validate_provider(source_provider), "playlist": str(source_ref)}, idx)
    if source_kind == "album":
        if str(source_ref).startswith(YT_ALBUM_PREFIX):
            prov = validate_provider(source_provider)
            tracks = fetch_yt_album_tracklist(prov, str(source_ref))
            if not (0 <= idx < len(tracks)):
                raise RuntimeError("Track not found")
            return resolve_yt_album_raw_track(prov, tracks[idx])
        return fetch_raw_track("provider.album_tracks", {"provider": validate_provider(source_provider), "album": str(source_ref)}, idx)
    raise RuntimeError(f"Unsupported track source: {source_kind}")


def add_track_to_playlist(target_provider, target_playlist_id, source_kind, source_provider, source_ref, track_index):
    target_provider = validate_provider(target_provider)
    pid = str(target_playlist_id or "").strip()
    if not pid:
        raise RuntimeError("Missing target playlist")
    ensure_running()
    raw = resolve_source_track(source_kind, source_provider, source_ref, track_index)
    clean_track = strip_track_index(raw)
    title = clean(raw.get("title") or raw.get("name") or "", 90)

    if pid.startswith(LOCAL_YT_PREFIX):
        pls = load_yt_playlists()
        target_name = ""
        found = False
        new_path = str(clean_track.get("path") or "")
        for pl in pls:
            if pl["id"] == pid:
                found = True
                target_name = pl["name"]
                if not new_path or not any(str(t.get("path") or "") == new_path for t in pl["tracks"]):
                    pl["tracks"].append(clean_track)
                break
        if not found:
            raise RuntimeError("Playlist not found")
        save_yt_playlists(pls)
        payload = fetch_playlists(target_provider, refresh=False)
        payload["addedTitle"] = title
        payload["playlistName"] = target_name
        return payload

    if target_provider in NATIVE_WRITABLE_PROVIDERS:
        remote_call("playlist.add", {"provider": target_provider, "playlist": pid, "tracks": [clean_track]}, timeout=15)
        payload = fetch_playlists(target_provider, refresh=True)
        payload["addedTitle"] = title
        return payload

    raise RuntimeError(f"Cannot add tracks to playlist on {target_provider}")


def remove_track_from_playlist(provider, playlist_id, track_index):
    provider = validate_provider(provider)
    pid = str(playlist_id or "").strip()
    idx = int(track_index)
    if pid.startswith(LOCAL_YT_PREFIX):
        pls = load_yt_playlists()
        for pl in pls:
            if pl["id"] == pid:
                if 0 <= idx < len(pl["tracks"]):
                    pl["tracks"].pop(idx)
                    save_yt_playlists(pls)
                    return {
                        "ok": True,
                        "provider": provider,
                        "playlist": pid,
                        "tracks": normalize_tracks(pl["tracks"]),
                        "playlists": fetch_playlists(provider, refresh=False).get("playlists", []),
                    }
                raise RuntimeError("Track index out of range")
        raise RuntimeError("Playlist not found")
    if provider in NATIVE_WRITABLE_PROVIDERS:
        ensure_running()
        remote_call("playlist.remove", {"provider": provider, "playlist": pid, "index": idx}, timeout=15)
        res = fetch_tracks(provider, pid)
        res["playlists"] = fetch_playlists(provider, refresh=True).get("playlists", [])
        return res
    raise RuntimeError(f"Cannot remove tracks from playlist on {provider}")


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
    if _art_cache().is_allowed_art_url(s):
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
        src_name, src_video = source_info_for_track(t)
        out.append({
            "index": int(idx),
            "title": title or f"Track {int(idx) + 1}",
            "artist": artist,
            "album": album,
            "artUrl": art_url,
            "sourceName": src_name,
            "sourceIsVideo": src_video,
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


SPOTIFY_EP_RE = re.compile(r"^spotify:episode:([A-Za-z0-9]{10,40})$")
SPOTIFY_TRACK_RE = re.compile(r"^spotify:track:([A-Za-z0-9]{10,40})$")
SPOTIFY_ALBUM_RE = re.compile(r"^spotify:album:([A-Za-z0-9]{10,40})$")
SPOTIFY_ID_RE = re.compile(r"^[A-Za-z0-9]{10,40}$")
SAFE_SOURCE_HOSTS = {
    "open.spotify.com",
    "www.youtube.com",
    "music.youtube.com",
    "youtu.be",
}


def source_info_for_track(track_obj):
    """Return (source_name, is_video) for a cliamp track dict, or ('', False) if local/unknown."""
    if not isinstance(track_obj, dict):
        return "", False
    path = str(track_obj.get("path") or "").strip()
    meta = track_obj.get("provider_meta") if isinstance(track_obj.get("provider_meta"), dict) else {}
    if SPOTIFY_EP_RE.match(path):
        return "Spotify", True
    if SPOTIFY_TRACK_RE.match(path) or SPOTIFY_ALBUM_RE.match(path):
        return "Spotify", False
    if meta.get("navidrome.id") or "/rest/stream" in path:
        return "Navidrome", False
    if YT_ID_RE.search(path):
        if str(meta.get("plugin.id") or "").lower() == "ytmusic" and "music.youtube.com" in path.lower():
            return "YT Music", False
        return "YouTube", True
    if meta.get("podcast.feed"):
        return "YouTube", True
    return "", False


def video_source_for_track(track_obj):
    name, _ = source_info_for_track(track_obj)
    return name


def is_watchable_track(track_obj):
    name, _ = source_info_for_track(track_obj)
    return name != ""


def navidrome_origin_from_path(path):
    """Return the configured Navidrome origin only when path matches the user's configured server."""
    try:
        nav_origin = _art_cache().get_configured_navidrome_origin()
        if not nav_origin:
            return ""
        nav_scheme, nav_host, nav_port, nav_base = nav_origin
        parsed = urllib.parse.urlsplit(str(path or "").strip())
        if parsed.username or parsed.password or "/rest/stream" not in (parsed.path or ""):
            return ""
        scheme = (parsed.scheme or "").lower()
        host = (parsed.hostname or "").lower().rstrip(".")
        port = parsed.port if parsed.port is not None else (443 if scheme == "https" else 80)
        if scheme == nav_scheme and host == nav_host and port == nav_port:
            default_port = 443 if nav_scheme == "https" else 80
            host_fmt = f"[{nav_host}]" if ":" in nav_host else nav_host
            netloc = host_fmt if nav_port == default_port else f"{host_fmt}:{nav_port}"
            return f"{nav_scheme}://{netloc}{nav_base}/"
    except Exception:
        pass
    return ""


def validate_external_url(url, allow_navidrome_origin=""):
    s = str(url or "").strip()
    if not s or len(s) > 2048 or re.search(r"[\x00-\x1f\x7f]", s):
        return False
    try:
        parsed = urllib.parse.urlsplit(s)
        port = parsed.port
    except ValueError:
        return False
    if parsed.username or parsed.password:
        return False
    scheme = (parsed.scheme or "").lower()
    host = (parsed.hostname or "").lower().rstrip(".")
    if not host:
        return False
    if scheme == "https" and (port is None or port == 443) and host in SAFE_SOURCE_HOSTS:
        return True
    if allow_navidrome_origin and scheme in ("http", "https"):
        nav_origin = _art_cache().get_configured_navidrome_origin()
        if nav_origin:
            nav_scheme, nav_host, nav_port, _nav_base = nav_origin
            eff_port = port if port is not None else (443 if scheme == "https" else 80)
            if scheme == nav_scheme and host == nav_host and eff_port == nav_port:
                return True
    return False


def build_video_url(raw_track, position_secs=0, prefer_ytmusic=False):
    if not isinstance(raw_track, dict):
        raise RuntimeError("No track selected")
    path = str(raw_track.get("path") or "").strip()
    pos = max(0, int(float(position_secs or 0)))

    sm = SPOTIFY_EP_RE.match(path)
    if sm:
        url = f"https://open.spotify.com/episode/{sm.group(1)}"
        if pos > 5:
            url += f"?t={pos}"
        return url, ""

    tm = SPOTIFY_TRACK_RE.match(path)
    if tm:
        return f"https://open.spotify.com/track/{tm.group(1)}", ""

    am = SPOTIFY_ALBUM_RE.match(path)
    if am:
        return f"https://open.spotify.com/album/{am.group(1)}", ""

    ym = YT_ID_RE.search(path)
    if ym:
        host = "music.youtube.com" if prefer_ytmusic else "www.youtube.com"
        url = f"https://{host}/watch?v={ym.group(1)}"
        if pos > 5:
            url += f"&t={pos}s"
        return url, ""

    nav_origin = navidrome_origin_from_path(path)
    if nav_origin:
        return nav_origin, nav_origin

    # RSS audio podcast episode: look up matching YouTube video first, fall back to YouTube search
    title = clean(raw_track.get("title") or raw_track.get("name") or "", 100)
    artist = clean(raw_track.get("artist") or raw_track.get("album") or "", 70)
    q = clean(f"{artist} {title}", 120) or title
    if not q:
        raise RuntimeError("No source URL available for this item")
    try:
        res = remote_call("provider.search", {"provider": "ytmusic", "query": q, "limit": 1}, timeout=12)
        items = res.get("items") or res.get("tracks") or []
        if items and isinstance(items[0], dict):
            ym2 = YT_ID_RE.search(str(items[0].get("path") or ""))
            if ym2:
                url = f"https://www.youtube.com/watch?v={ym2.group(1)}"
                if pos > 5:
                    url += f"&t={pos}s"
                return url, ""
    except Exception:
        pass
    return "https://www.youtube.com/results?" + urllib.parse.urlencode({"search_query": q}), ""


def launch_url_and_pause(url, allow_navidrome_origin="", title=""):
    if not validate_external_url(url, allow_navidrome_origin=allow_navidrome_origin):
        raise RuntimeError("Refused unsafe source URL")
    try:
        snap = run_cliamp(["remote", "state"], timeout=4)
        player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
        if str(player.get("state") or "").lower() == "playing":
            remote_call("player.pause", {}, timeout=4)
    except Exception:
        pass

    subprocess.Popen(
        ["xdg-open", url],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    out = build_snapshot()
    out["videoUrl"] = url
    out["videoTitle"] = clean(title, 90)
    return out


def launch_video_for_track(raw_track, prefer_ytmusic=False):
    ensure_running()
    pos = 0
    raw_path = str((raw_track or {}).get("path") or "")
    try:
        snap = run_cliamp(["remote", "state"], timeout=4)
        player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
        cur = snap.get("track") if isinstance(snap.get("track"), dict) else {}
        if not raw_track:
            raw_track = cur
            raw_path = str(cur.get("path") or "")
        if raw_path and str(cur.get("path") or "") == raw_path:
            pos = int(float(player.get("position") or 0))
    except Exception:
        pass

    url, nav_origin = build_video_url(raw_track, position_secs=pos, prefer_ytmusic=prefer_ytmusic)
    title = clean((raw_track or {}).get("title") or (raw_track or {}).get("name") or "", 90)
    return launch_url_and_pause(url, allow_navidrome_origin=nav_origin, title=title)


def launch_collection_source(provider, kind, item_id):
    provider = validate_provider(provider)
    cid = str(item_id or "").strip()
    if provider == "spotify":
        if kind == "album":
            aid = cid.split(":")[-1] if cid.startswith("spotify:album:") else cid
            if not SPOTIFY_ID_RE.match(aid):
                raise RuntimeError("Invalid Spotify album id")
            return launch_url_and_pause(f"https://open.spotify.com/album/{aid}")
        if kind == "playlist":
            if cid == "YOUR MUSIC":
                return launch_url_and_pause("https://open.spotify.com/collection/tracks")
            if SPOTIFY_ID_RE.match(cid):
                return launch_url_and_pause(f"https://open.spotify.com/playlist/{cid}")
            raise RuntimeError("Invalid Spotify playlist id")
    if provider in YT_PROVIDERS and kind == "playlist" and cid and not cid.startswith(LOCAL_YT_PREFIX):
        host = "music.youtube.com" if provider == "ytmusic" else "www.youtube.com"
        return launch_url_and_pause(f"https://{host}/playlist?" + urllib.parse.urlencode({"list": cid}))
    raise RuntimeError(f"Cannot open {kind} on {provider}")


def build_snapshot():
    cliamp_installed = is_cliamp_installed()
    cliamp_running = False
    snap = {}
    q_res = {}
    if cliamp_installed:
        try:
            ensure_running()
            snap = run_cliamp(["remote", "state"], timeout=4)
            q_res = remote_call("queue.list", {"limit": 200}, timeout=5)
            cliamp_running = True
        except Exception:
            snap = {}
            q_res = {}
            cliamp_running = False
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
    ctx = load_context_state()
    if ctx.get("active"):
        ctx_key_set = set(ctx.get("contextKeys") or [])
        raw_dicts = [item for item in raw_items if isinstance(item, dict)]
        item_keys = [canonical_track_key(item) for item in raw_dicts]
        if not raw_dicts or (ctx_key_set and not any(k in ctx_key_set for k in item_keys)):
            clear_context_state()
            visible_queue = [t for t in all_queue if t["index"] != hide_idx]
        else:
            # Show ONLY explicitly queued tracks in the Queue tab while the full playlist/album runs as playback context
            exp_remaining = {}
            for k in (ctx.get("explicitKeys") or []):
                exp_remaining[k] = exp_remaining.get(k, 0) + 1
            ordered_pairs = []
            for pos_i, t in enumerate(all_queue):
                k = item_keys[pos_i] if pos_i < len(item_keys) else ""
                ordered_pairs.append((0 if t["index"] >= idx else 1, pos_i, t, k))
            ordered_pairs.sort(key=lambda tup: (tup[0], tup[1]))
            chosen_indices = set()
            for _, _, t, k in ordered_pairs:
                if t["index"] == hide_idx:
                    continue
                if k and exp_remaining.get(k, 0) > 0:
                    exp_remaining[k] -= 1
                    chosen_indices.add(t["index"])
            visible_queue = [t for t in all_queue if t["index"] in chosen_indices]
    else:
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

    available_providers, live_provider_ids, service_status = fetch_available_providers_with_status(cliamp_running=cliamp_running)
    installed_browsers = detect_installed_browsers()
    installed_agents = detect_installed_agents()
    agent_prompts = build_agent_prompts_map()
    enabled_sources = load_enabled_sources(available_providers)
    settings_obj = snap.get("settings") if isinstance(snap.get("settings"), dict) else {}
    vis_active, vis_list = fetch_visualizers() if cliamp_running else (load_saved_visualizer(), list(FALLBACK_VISUALIZERS))
    snap_vis = clean(settings_obj.get("visualizer") or "", 48)
    if snap_vis and VISUALIZER_RE.match(snap_vis):
        vis_active = snap_vis
        save_visualizer_name(vis_active)

    cur_src_name, cur_src_video = source_info_for_track(track_obj)
    if not cur_src_name:
        cur_src_name, cur_src_video = source_info_for_track(cur_track_obj)

    dur_secs = int(float(player.get("duration") or track_obj.get("duration") or cur_track_obj.get("duration") or 0))
    pos_secs = max(0.0, float(player.get("position") or 0))
    if dur_secs > 0:
        pos_secs = min(pos_secs, float(dur_secs))
    seekable = bool(player.get("seekable")) if "seekable" in player else (dur_secs > 0)

    return {
        "ok": True,
        "cliampInstalled": cliamp_installed,
        "cliampRunning": cliamp_running,
        "state": clean(player.get("state") or "stopped", 20).lower(),
        "title": title,
        "artist": artist,
        "album": album,
        "artUrl": art_url,
        "index": idx,
        "shuffle": bool(q_meta.get("shuffle", False)),
        "repeat": clean(q_meta.get("repeat") or "off", 16).capitalize(),
        "position": round(pos_secs, 2),
        "duration": dur_secs,
        "seekable": seekable,
        "visualizer": vis_active,
        "visualizers": vis_list,
        "spotifySignedIn": spotify_signed_in(available_providers),
        "canWatchVideo": cur_src_name != "",
        "videoSource": cur_src_name,
        "videoSourceIsVideo": cur_src_video,
        "queue": visible_queue,
        "availableProviders": available_providers,
        "enabledSources": enabled_sources,
        "serviceStatus": service_status,
        "installedBrowsers": installed_browsers,
        "installedAgents": installed_agents,
        "agentPrompts": agent_prompts,
        "uiPrefs": load_ui_prefs(),
    }


def fetch_progress():
    ensure_running()
    snap = run_cliamp(["remote", "state"], timeout=3)
    player = snap.get("player") if isinstance(snap.get("player"), dict) else {}
    q_meta = snap.get("queue") if isinstance(snap.get("queue"), dict) else {}
    track_obj = snap.get("track") if isinstance(snap.get("track"), dict) else {}
    cur_track_obj = q_meta.get("current") if isinstance(q_meta.get("current"), dict) else {}
    dur_secs = int(float(player.get("duration") or track_obj.get("duration") or cur_track_obj.get("duration") or 0))
    pos_secs = max(0.0, float(player.get("position") or 0))
    if dur_secs > 0:
        pos_secs = min(pos_secs, float(dur_secs))
    seekable = bool(player.get("seekable")) if "seekable" in player else (dur_secs > 0)
    return {
        "ok": True,
        "state": clean(player.get("state") or "stopped", 20).lower(),
        "title": clean(track_obj.get("title") or cur_track_obj.get("title") or "", 100),
        "position": round(pos_secs, 2),
        "duration": dur_secs,
        "seekable": seekable,
    }


def seek_position(seconds):
    ensure_running()
    pos = max(0.0, float(seconds))
    remote_call("player.seek", {"position": pos}, timeout=6)
    out = fetch_progress()
    if out.get("duration", 0) > 0 and abs(out.get("position", 0) - pos) > 3:
        out["position"] = round(min(pos, float(out["duration"])), 2)
    return out


def seek_delta(delta_seconds):
    ensure_running()
    remote_call("player.seek", {"delta": float(delta_seconds)}, timeout=6)
    return fetch_progress()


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
        cpath = os.path.join(CACHE_DIR, f"{name}.json")
        atomic_write_json(cpath, payload)
    except OSError:
        pass


def fetch_playlists(provider, refresh=False):
    provider = validate_provider(provider)
    if provider == "podcast":
        sorted_items, sort_mode, has_custom = apply_playlist_sort("podcast", public_podcast_items(load_saved_podcasts()))
        return {
            "ok": True,
            "provider": "podcast",
            "playlists": sorted_items,
            "sortMode": sort_mode,
            "hasCustomOrder": has_custom,
        }

    ttl = CACHE_TTL.get(provider, 60)
    cached = load_cache(f"playlists-{provider}", ttl, refresh)
    if cached is not None:
        base_items = []
        for p in (cached.get("playlists") or []):
            if not isinstance(p, dict):
                continue
            item = dict(p)
            pid_c = str(item.get("id") or "")
            item["canDelete"] = is_playlist_deletable(provider, pid_c)
            item["canRemoveTrack"] = is_playlist_track_removable(provider, pid_c)
            base_items.append(item)
        if provider in YT_PROVIDERS:
            remote_only = [p for p in base_items if not str(p.get("id") or "").startswith(LOCAL_YT_PREFIX)]
            base_items = public_yt_playlists(provider) + remote_only
        sorted_items, sort_mode, has_custom = apply_playlist_sort(provider, base_items)
        annotated, hidden_count = annotate_playlists_hidden(provider, sorted_items)
        annotated, needs_art = apply_playlist_most_played_art(provider, annotated)
        return {
            "ok": True,
            "provider": provider,
            "playlists": annotated,
            "sortMode": sort_mode,
            "hasCustomOrder": has_custom,
            "hiddenCount": hidden_count,
            "needsArtHydrate": needs_art,
        }

    ensure_running()
    items = []
    used_subsonic = False
    if provider == "navidrome" and load_navidrome_config() is not None:
        try:
            sub = navidrome_subsonic_call("getPlaylists", {})
            raw_pl = (sub.get("playlists") or {}).get("playlist") or []
            if isinstance(raw_pl, dict):
                raw_pl = [raw_pl]
            for p in raw_pl[:200]:
                if not isinstance(p, dict):
                    continue
                pid = str(p.get("id") or "")
                name = clean(p.get("name") or pid, 90)
                if not pid or not name:
                    continue
                count = p.get("songCount")
                items.append({
                    "id": pid[:200],
                    "name": name,
                    "provider": "navidrome",
                    "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
                    "artUrl": "",
                    "writable": True,
                    "canDelete": True,
                    "canRemoveTrack": False,
                })
            used_subsonic = True
        except Exception:
            items = []

    if not used_subsonic:
        res = remote_call("provider.playlists", {"provider": provider, "limit": 200}, timeout=15)
        raw = res.get("items") or res.get("playlists") or []
        for p in raw[:200]:
            if not isinstance(p, dict):
                continue
            pid = str(p.get("id") or p.get("name") or "")
            name = clean(p.get("name") or pid, 90)
            if not pid or not name:
                continue
            count = p.get("track_count")
            section = str(p.get("section") or "")
            writable = is_playlist_writable(provider, pid, section)
            can_delete = is_playlist_deletable(provider, pid, section)
            can_remove_track = is_playlist_track_removable(provider, pid, section)
            items.append({
                "id": pid[:200],
                "name": name,
                "provider": provider,
                "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
                "artUrl": clean_art_url(p.get("album_art_url") or p.get("cover_art_url") or ""),
                "writable": writable,
                "canDelete": can_delete,
                "canRemoveTrack": can_remove_track,
            })
    payload = {"ok": True, "provider": provider, "playlists": items}
    save_cache(f"playlists-{provider}", ttl, payload)
    combined = (public_yt_playlists(provider) + items) if provider in YT_PROVIDERS else items
    sorted_items, sort_mode, has_custom = apply_playlist_sort(provider, combined)
    annotated, hidden_count = annotate_playlists_hidden(provider, sorted_items)
    annotated, needs_art = apply_playlist_most_played_art(provider, annotated)
    return {
        "ok": True,
        "provider": provider,
        "playlists": annotated,
        "sortMode": sort_mode,
        "hasCustomOrder": has_custom,
        "hiddenCount": hidden_count,
        "needsArtHydrate": needs_art,
    }


def fetch_artists(provider, refresh=False):
    provider = validate_provider(provider)
    ttl = CACHE_TTL.get(provider, 60)
    cached = load_cache(f"artists-{provider}", ttl, refresh)
    if cached is not None:
        if provider == "navidrome" and load_navidrome_config() is not None:
            cached_list = cached.get("artists") or []
            if cached_list and not any(isinstance(a, dict) and a.get("artUrl") for a in cached_list):
                cached = None
        if cached is not None:
            return cached

    ensure_running()
    items = []
    used_subsonic = False
    if provider == "navidrome" and load_navidrome_config() is not None:
        try:
            sub = navidrome_subsonic_call("getArtists", {})
            indexes = (sub.get("artists") or {}).get("index") or []
            if isinstance(indexes, dict):
                indexes = [indexes]
            for ix in indexes:
                if not isinstance(ix, dict):
                    continue
                ar_list = ix.get("artist") or []
                if isinstance(ar_list, dict):
                    ar_list = [ar_list]
                for a in ar_list:
                    if len(items) >= MAX_ITEMS:
                        break
                    if not isinstance(a, dict):
                        continue
                    aid = str(a.get("id") or "")
                    name = clean(a.get("name") or aid, 90)
                    if not aid or not name:
                        continue
                    count = a.get("albumCount")
                    art_url = clean_art_url(a.get("artistImageUrl") or "")
                    items.append({
                        "id": aid[:200],
                        "name": name,
                        "provider": "navidrome",
                        "count": int(count) if isinstance(count, (int, float)) and count >= 0 else -1,
                        "artUrl": art_url,
                    })
                if len(items) >= MAX_ITEMS:
                    break
            used_subsonic = len(items) > 0
        except Exception:
            items = []

    if not used_subsonic:
        res = remote_call("provider.artists", {"provider": provider, "limit": MAX_ITEMS}, timeout=15)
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
                "artUrl": clean_art_url(a.get("artist_image_url") or a.get("album_art_url") or ""),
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


def sort_albums_by_release(albums):
    return sorted(
        albums,
        key=lambda a: (
            0 if int(a.get("year") or 0) > 0 else 1,
            int(a.get("year") or 0),
            str(a.get("name") or "").lower(),
        ),
    )


def save_spotify_artist_cache(artist_map):
    if not artist_map:
        return
    try:
        os.makedirs(CACHE_DIR, mode=0o700, exist_ok=True)
        cpath = os.path.join(CACHE_DIR, "spotify-artists.json")
        existing = {}
        if os.path.isfile(cpath):
            try:
                with open(cpath, "r", encoding="utf-8") as fh:
                    loaded = json.load(fh)
                if isinstance(loaded, dict):
                    existing = loaded
            except (OSError, ValueError):
                pass
        existing.update(artist_map)
        # Keep cache bounded to most recent 40 artists
        if len(existing) > 40:
            keys = list(existing.keys())[-40:]
            existing = {k: existing[k] for k in keys}
        atomic_write_json(cpath, existing)
    except OSError:
        pass


def load_spotify_artist_cache(artist_id):
    cpath = os.path.join(CACHE_DIR, "spotify-artists.json")
    if os.path.isfile(cpath):
        try:
            with open(cpath, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            if isinstance(data, dict) and isinstance(data.get(artist_id), list):
                return data[artist_id]
        except (OSError, ValueError):
            pass
    return None


def itunes_get_json(endpoint, params, timeout=5):
    """Fetch bounded JSON from fixed Apple iTunes HTTPS API for album discographies."""
    if endpoint not in ("search", "lookup"):
        return {}
    url = f"https://itunes.apple.com/{endpoint}?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": "omarchy-cliamp/1.2"})
    with _NO_REDIRECT_OPENER.open(req, timeout=timeout) as resp:
        raw = resp.read(262144)
    data = json.loads(raw.decode("utf-8", errors="replace"))
    return data if isinstance(data, dict) else {}


def itunes_art_hi(url):
    u = clean_art_url(url)
    if not u:
        return ""
    return re.sub(r"/\d+x\d+bb\.", "/600x600bb.", u)


def save_json_map_cache(filename, updates, max_keys=40):
    if not updates:
        return
    try:
        os.makedirs(CACHE_DIR, mode=0o700, exist_ok=True)
        cpath = os.path.join(CACHE_DIR, filename)
        existing = {}
        if os.path.isfile(cpath):
            try:
                with open(cpath, "r", encoding="utf-8") as fh:
                    loaded = json.load(fh)
                if isinstance(loaded, dict):
                    existing = loaded
            except (OSError, ValueError):
                pass
        existing.update(updates)
        if len(existing) > max_keys:
            keys = list(existing.keys())[-max_keys:]
            existing = {k: existing[k] for k in keys}
        atomic_write_json(cpath, existing)
    except OSError:
        pass


def load_json_map_cache(filename, key):
    cpath = os.path.join(CACHE_DIR, filename)
    if os.path.isfile(cpath):
        try:
            with open(cpath, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            if isinstance(data, dict) and key in data:
                return data[key]
        except (OSError, ValueError):
            pass
    return None


def normalize_itunes_albums(results, provider, artist_id_filter=None):
    albums = []
    seen = set()
    for item in (results or [])[:80]:
        if not isinstance(item, dict):
            continue
        if item.get("wrapperType") != "collection" and item.get("collectionType") != "Album":
            continue
        cid = str(item.get("collectionId") or "")
        if not DIGITS_RE.match(cid):
            continue
        if artist_id_filter is not None and str(item.get("artistId") or "") != str(artist_id_filter):
            continue
        name = clean(item.get("collectionName") or "", 95)
        if not name:
            continue
        artist = clean(item.get("artistName") or "", 70)
        rel = str(item.get("releaseDate") or "")
        year = int(rel[:4]) if len(rel) >= 4 and rel[:4].isdigit() else 0
        count = item.get("trackCount")
        count_int = int(count) if isinstance(count, (int, float)) and count >= 0 else -1
        dedupe = (name.lower(), year)
        if dedupe in seen:
            continue
        seen.add(dedupe)
        albums.append({
            "id": YT_ALBUM_PREFIX + cid,
            "name": name,
            "artist": artist,
            "year": year,
            "count": count_int,
            "artUrl": itunes_art_hi(item.get("artworkUrl100") or item.get("artworkUrl60") or ""),
            "provider": provider,
        })
    return sort_albums_by_release(albums)


def build_yt_artist_matches(query, provider):
    q_low = clean(query, 120).lower()
    if len(q_low) < 2:
        return [], {}
    try:
        data = itunes_get_json("search", {"term": query, "entity": "album", "limit": 50}, timeout=5)
    except Exception:
        return [], {}

    grouped = {}
    for item in (data.get("results") or [])[:80]:
        if not isinstance(item, dict):
            continue
        artist_id = str(item.get("artistId") or "")
        artist_name = clean(item.get("artistName") or "", 90)
        if not DIGITS_RE.match(artist_id) or not artist_name:
            continue
        score = match_score(artist_name, q_low)
        if score == 0:
            continue
        entry = grouped.get(artist_id)
        if entry is None:
            entry = {"id": artist_id, "name": artist_name, "score": score, "raw": []}
            grouped[artist_id] = entry
        entry["raw"].append(item)

    ranked = sorted(
        grouped.values(),
        key=lambda e: (-e["score"], -len(e["raw"]), e["name"].lower()),
    )[:4]

    artist_rows = []
    cache_map = {}
    for entry in ranked:
        albs = normalize_itunes_albums(entry["raw"], provider)
        if not albs:
            continue
        yt_aid = YT_ARTIST_PREFIX + entry["id"]
        cache_map[yt_aid] = albs
        artist_rows.append({
            "kind": "artist",
            "id": yt_aid,
            "name": entry["name"],
            "count": len(albs),
            "provider": provider,
            "source": provider,
        })
    return artist_rows, cache_map


def fetch_yt_album_tracklist(provider, album_id):
    cid = str(album_id)[len(YT_ALBUM_PREFIX):] if str(album_id).startswith(YT_ALBUM_PREFIX) else str(album_id)
    if not DIGITS_RE.match(cid):
        raise RuntimeError("Invalid album id")
    cache_key = YT_ALBUM_PREFIX + cid
    cached = load_json_map_cache("yt-albums.json", cache_key)
    if isinstance(cached, list) and cached:
        return cached

    data = itunes_get_json("lookup", {"id": cid, "entity": "song", "limit": 100}, timeout=6)
    tracks = []
    for item in (data.get("results") or [])[:200]:
        if not isinstance(item, dict) or item.get("wrapperType") != "track":
            continue
        title = clean(item.get("trackName") or "", 100)
        if not title:
            continue
        artist = clean(item.get("artistName") or "", 70)
        album = clean(item.get("collectionName") or "", 80)
        ms = item.get("trackTimeMillis")
        secs = int(float(ms) / 1000.0) if isinstance(ms, (int, float)) and ms > 0 else 0
        art_url = itunes_art_hi(item.get("artworkUrl100") or item.get("artworkUrl60") or "")
        tracks.append({
            "index": len(tracks),
            "title": title,
            "artist": artist,
            "album": album,
            "artUrl": art_url,
            "duration": fmt_dur(secs),
            "duration_secs": secs,
        })
    if tracks:
        save_json_map_cache("yt-albums.json", {cache_key: tracks}, max_keys=40)
    return tracks


def resolve_yt_album_raw_track(provider, track_meta):
    q = clean(f"{track_meta.get('artist', '')} {track_meta.get('title', '')}", 120)
    res = remote_call("provider.search", {"provider": provider, "query": q, "limit": 1}, timeout=20)
    items = res.get("items") or res.get("tracks") or []
    if not items or not isinstance(items[0], dict):
        raise RuntimeError(f"Could not find \"{track_meta.get('title', '')}\" on {provider}")
    raw = strip_track_index(dict(items[0]))
    if track_meta.get("title"):
        raw["title"] = track_meta["title"]
    if track_meta.get("artist"):
        raw["artist"] = track_meta["artist"]
    if track_meta.get("album"):
        raw["album"] = track_meta["album"]
    if track_meta.get("artUrl"):
        raw["album_art_url"] = track_meta["artUrl"]
    return raw


def resolve_yt_album_tracks_batch(provider, album_id):
    meta_tracks = fetch_yt_album_tracklist(provider, album_id)
    if not meta_tracks:
        raise RuntimeError("No tracks found for album")
    ordered = [None] * len(meta_tracks)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        futs = {pool.submit(resolve_yt_album_raw_track, provider, t): i for i, t in enumerate(meta_tracks[:30])}
        for fut in concurrent.futures.as_completed(futs):
            idx = futs[fut]
            try:
                ordered[idx] = fut.result()
            except Exception:
                pass
    resolved = [x for x in ordered if isinstance(x, dict)]
    if not resolved:
        raise RuntimeError("Could not resolve album tracks on YouTube")
    return resolved


EP_DATE_RE = re.compile(r"\b(20\d{2})-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])\b")
EP_NUM_RE = re.compile(r"(?:#|\b(?:ep\.?|episode)\s*#?\s*)(\d{1,5})\b", re.IGNORECASE)


def podcast_episode_sort_key(item, orig_pos):
    if not isinstance(item, dict):
        return (0, "", 0, 0, orig_pos)
    meta = item.get("provider_meta") if isinstance(item.get("provider_meta"), dict) else {}
    pub = str(meta.get("podcast.published") or "").strip()
    title = str(item.get("title") or item.get("name") or "")
    if not pub:
        dm = EP_DATE_RE.search(title)
        if dm:
            pub = dm.group(0)
    year = item.get("year")
    year_int = int(year) if isinstance(year, (int, float)) and year > 0 else (int(pub[:4]) if len(pub) >= 4 and pub[:4].isdigit() else 0)
    ep_num = 0
    nm = EP_NUM_RE.search(title)
    if nm:
        try:
            ep_num = int(nm.group(1))
        except ValueError:
            ep_num = 0
    elif isinstance(item.get("track_number"), (int, float)) and item.get("track_number") > 0:
        ep_num = int(item.get("track_number"))

    # Negate numeric fields for descending sort; keep ISO date string via inverted ordinal tuple
    pub_tuple = tuple(-int(p) for p in pub.split("-")) if re.match(r"^\d{4}-\d{2}-\d{2}$", pub) else (0, 0, 0)
    has_date = 0 if pub_tuple != (0, 0, 0) else 1
    has_year = 0 if year_int > 0 else 1
    has_ep = 0 if ep_num > 0 else 1
    return (has_date, pub_tuple, has_year, -year_int, has_ep, -ep_num, orig_pos)


def sort_podcast_episodes_latest(raw_episodes):
    indexed = list(enumerate(raw_episodes or []))
    indexed.sort(key=lambda pair: podcast_episode_sort_key(pair[1], pair[0]))
    return [item for _, item in indexed]


def save_podcast_show_episodes(show_id, raw_episodes):
    if not show_id or not raw_episodes:
        return
    ordered = sort_podcast_episodes_latest([strip_track_index(x) for x in raw_episodes[:60] if isinstance(x, dict)])
    save_json_map_cache(
        "podcast-shows.json",
        {show_id: {"ts": time.time(), "items": ordered}},
        max_keys=40,
    )


def fetch_podcast_show_raw_episodes(show_id, force_refresh=False):
    sid = str(show_id or "")
    if not force_refresh:
        cached = load_json_map_cache("podcast-shows.json", sid)
        if isinstance(cached, dict) and isinstance(cached.get("items"), list) and cached["items"]:
            if time.time() - float(cached.get("ts") or 0) < 300:
                return sort_podcast_episodes_latest(cached["items"])

    ensure_running()
    if sid.startswith(SPOTIFY_PODCAST_PREFIX):
        q = clean(sid[len(SPOTIFY_PODCAST_PREFIX):], 120)
        if not q:
            return []
        _, _, episodes = fetch_spotify_search_pages(q, need_episodes=True)
        raw = sort_podcast_episodes_latest([strip_track_index(ep) for ep in episodes[:50] if isinstance(ep, dict)])
        if raw:
            save_podcast_show_episodes(sid, raw)
        return raw

    if sid.startswith(YT_PODCAST_PREFIX):
        payload = sid[len(YT_PODCAST_PREFIX):]
        if "\t" in payload:
            channel, orig_q = payload.split("\t", 1)
        else:
            channel, orig_q = payload, payload
        channel = clean(channel, 90)
        search_q = clean(channel if "podcast" in channel.lower() else f"{channel} podcast", 120)
        res = remote_call("provider.search", {"provider": "ytmusic", "query": search_q, "limit": 30}, timeout=20)
        raw_all = [t for t in (res.get("items") or res.get("tracks") or [])[:50] if isinstance(t, dict)]
        chan_low = channel.lower()
        exact = [t for t in raw_all if clean(t.get("artist") or "", 90).lower() == chan_low]
        chosen = exact if len(exact) >= 2 else raw_all
        raw = sort_podcast_episodes_latest([strip_track_index(t) for t in chosen[:40]])
        if raw:
            save_podcast_show_episodes(sid, raw)
        return raw

    return []


def search_youtube_podcast_shows(query):
    q = clean(query, 120)
    if not q:
        return [], {}
    yt_q = q if "podcast" in q.lower() else f"{q} podcast"
    try:
        res = remote_call("provider.search", {"provider": "ytmusic", "query": yt_q, "limit": 25}, timeout=20)
        raw_items = [t for t in (res.get("items") or res.get("tracks") or [])[:35] if isinstance(t, dict)]
    except Exception:
        return [], {}

    grouped = {}
    order = []
    for item in raw_items:
        channel = clean(item.get("artist") or "", 80)
        if not channel:
            continue
        key = channel.lower()
        if key not in grouped:
            grouped[key] = {"name": channel, "items": []}
            order.append(key)
        grouped[key]["items"].append(item)

    q_low = q.lower()
    ranked = sorted(
        grouped.values(),
        key=lambda g: (
            -(1 if match_score(g["name"], q_low) > 0 else 0),
            -(1 if len(g["items"]) >= 2 else 0),
            -len(g["items"]),
        ),
    )[:3]

    cards = []
    ep_cache = {}
    for g in ranked:
        eps = g["items"]
        if not eps:
            continue
        sid = f"{YT_PODCAST_PREFIX}{g['name']}\t{q}"[:240]
        art = ""
        for ep in eps:
            art = clean_art_url(ep.get("album_art_url") or "") or youtube_thumb_url(ep.get("path"))
            if art:
                break
        ep_cache[sid] = eps
        cards.append({
            "_podcastCard": True,
            "kind": "album",
            "id": sid,
            "name": g["name"],
            "artist": f"{g['name']} · YouTube",
            "sortArtist": g["name"],
            "year": 0,
            "count": len(eps),
            "artUrl": art,
            "provider": "podcast",
            "source": "youtube",
        })
    return cards, ep_cache


def match_score(name, query_low):
    low = str(name or "").strip().lower()
    if not low or not query_low:
        return 0
    if low == query_low:
        return 3
    if low.startswith(query_low):
        return 2
    if query_low in low:
        return 1
    return 0


def build_spotify_artist_matches(raw_albums, query):
    q_low = clean(query, 120).lower()
    if not q_low:
        return [], {}

    grouped = {}
    for item in raw_albums:
        if not isinstance(item, dict):
            continue
        meta = item.get("provider_meta") if isinstance(item.get("provider_meta"), dict) else {}
        path = str(item.get("path") or "")
        aid = str(meta.get("albumID") or (path.split(":")[-1] if path.startswith("spotify:album:") else "") or "")
        title = clean(item.get("title") or item.get("name") or "", 95)
        if not aid or not title:
            continue
        raw_artist = clean(item.get("artist") or "", 120)
        year = item.get("year")
        year_int = int(year) if isinstance(year, (int, float)) and year > 0 else 0
        count = item.get("track_count")
        count_int = int(count) if isinstance(count, (int, float)) and count >= 0 else -1
        art_url = clean_art_url(item.get("album_art_url") or item.get("cover_art_url") or "")

        parts = [p.strip() for p in raw_artist.split(",") if p.strip()]
        for artist_name in parts:
            score = match_score(artist_name, q_low)
            if score == 0:
                continue
            key = artist_name.lower()
            entry = grouped.get(key)
            if entry is None:
                entry = {"name": artist_name, "score": score, "albums": [], "seen": set()}
                grouped[key] = entry
            elif score > entry["score"]:
                entry["score"] = score
            dedupe_key = (title.lower(), year_int)
            if dedupe_key in entry["seen"]:
                continue
            entry["seen"].add(dedupe_key)
            entry["albums"].append({
                "id": aid[:200],
                "name": title,
                "artist": raw_artist,
                "year": year_int,
                "count": count_int,
                "artUrl": art_url,
                "provider": "spotify",
            })

    ranked = sorted(
        grouped.values(),
        key=lambda e: (-e["score"], -len(e["albums"]), e["name"].lower()),
    )[:4]

    artist_rows = []
    cache_map = {}
    for entry in ranked:
        sorted_albums = sort_albums_by_release(entry["albums"])
        if not sorted_albums:
            continue
        sp_artist_id = "spotify-artist:" + entry["name"]
        cache_map[sp_artist_id] = sorted_albums
        artist_rows.append({
            "kind": "artist",
            "id": sp_artist_id[:200],
            "name": entry["name"],
            "count": len(sorted_albums),
            "provider": "spotify",
            "source": "spotify",
        })
    return artist_rows, cache_map


def fetch_artist_albums(provider, artist_id):
    provider = validate_provider(provider)
    aid = str(artist_id)
    if provider == "spotify":
        cached = load_spotify_artist_cache(aid)
        if cached is not None:
            return {
                "ok": True,
                "provider": "spotify",
                "artist": aid[:200],
                "albums": sort_albums_by_release(cached),
            }
        artist_name = aid[len("spotify-artist:"):] if aid.startswith("spotify-artist:") else aid
        ensure_running()
        raw_albums, _, _ = fetch_spotify_search_pages(artist_name, need_episodes=False)
        _, cache_map = build_spotify_artist_matches(raw_albums, artist_name)
        albums = cache_map.get(aid)
        if albums is None and cache_map:
            albums = next(iter(cache_map.values()))
        if albums:
            save_spotify_artist_cache({aid: albums})
        return {
            "ok": True,
            "provider": "spotify",
            "artist": aid[:200],
            "albums": sort_albums_by_release(albums or []),
        }

    if provider in YT_PROVIDERS and aid.startswith(YT_ARTIST_PREFIX):
        raw_id = aid[len(YT_ARTIST_PREFIX):]
        albums = []
        if DIGITS_RE.match(raw_id):
            try:
                data = itunes_get_json("lookup", {"id": raw_id, "entity": "album", "limit": 60}, timeout=6)
                albums = normalize_itunes_albums(data.get("results"), provider, artist_id_filter=raw_id)
            except Exception:
                albums = []
        if not albums:
            cached = load_json_map_cache("yt-artists.json", aid)
            if isinstance(cached, list):
                albums = [dict(a, provider=provider) for a in cached if isinstance(a, dict)]
        if albums:
            save_json_map_cache("yt-artists.json", {aid: albums}, max_keys=40)
        return {
            "ok": True,
            "provider": provider,
            "artist": aid[:200],
            "albums": sort_albums_by_release(albums),
        }

    ensure_running()
    res = remote_call(
        "provider.artist_albums",
        {"provider": provider, "artist": aid, "limit": MAX_ITEMS},
        timeout=15,
    )
    return {
        "ok": True,
        "provider": provider,
        "artist": aid[:200],
        "albums": sort_albums_by_release(normalize_albums(res.get("items"), provider)),
    }


def annotate_playlist_tracks(provider, playlist_id, raw_tracks):
    hidden_set = get_hidden_set(provider, playlist_id)
    norm = normalize_tracks(raw_tracks)
    raw_dicts = [t for t in (raw_tracks or [])[:MAX_ITEMS] if isinstance(t, dict)]
    hidden_count = 0
    for i, tr in enumerate(norm):
        raw_t = raw_dicts[i] if i < len(raw_dicts) else None
        tkey = track_identity_key(raw_t, tr)
        is_hidden = tkey in hidden_set
        if is_hidden:
            hidden_count += 1
        tr["trackKey"] = tkey
        tr["hidden"] = is_hidden
    return norm, hidden_count


def fetch_tracks(provider, playlist_id):
    provider = validate_provider(provider)
    pid = str(playlist_id)
    if pid.startswith(LOCAL_YT_PREFIX):
        pl = find_yt_playlist(pid)
        tracks, hidden_count = annotate_playlist_tracks(provider, pid, pl["tracks"])
        top_art = compute_playlist_top_art(provider, pid, pl["tracks"], tracks)
        return {
            "ok": True,
            "provider": provider,
            "playlist": pid[:200],
            "hiddenCount": hidden_count,
            "topArtUrl": top_art,
            "tracks": tracks,
        }
    ensure_running()
    res = remote_call(
        "provider.tracks",
        {"provider": provider, "playlist": pid, "limit": 200},
        timeout=15,
    )
    raw_items = res.get("items") or res.get("tracks") or []
    tracks, hidden_count = annotate_playlist_tracks(provider, pid, raw_items)
    top_art = compute_playlist_top_art(provider, pid, raw_items, tracks)
    return {
        "ok": True,
        "provider": provider,
        "playlist": pid[:200],
        "hiddenCount": hidden_count,
        "topArtUrl": top_art,
        "tracks": tracks,
    }


def fetch_album_tracks(provider, album_id):
    provider = validate_provider(provider)
    aid = str(album_id)
    if aid.startswith(SPOTIFY_PODCAST_PREFIX) or aid.startswith(YT_PODCAST_PREFIX):
        raw_eps = fetch_podcast_show_raw_episodes(aid)
        tracks = normalize_tracks(raw_eps)
        if aid.startswith(SPOTIFY_PODCAST_PREFIX):
            for t in tracks:
                if not t.get("artist"):
                    t["artist"] = "Spotify Podcast"
        return {
            "ok": True,
            "provider": provider,
            "album": aid[:240],
            "tracks": tracks,
        }
    if provider in YT_PROVIDERS and aid.startswith(YT_ALBUM_PREFIX):
        tracks = fetch_yt_album_tracklist(provider, aid)
        return {
            "ok": True,
            "provider": provider,
            "album": aid[:200],
            "tracks": [
                {
                    "index": t["index"],
                    "title": t["title"],
                    "artist": t["artist"],
                    "album": t["album"],
                    "artUrl": t["artUrl"],
                    "duration": t["duration"],
                }
                for t in tracks
            ],
        }
    ensure_running()
    res = remote_call(
        "provider.album_tracks",
        {"provider": provider, "album": aid, "limit": 200},
        timeout=15,
    )
    raw_items = res.get("items") or res.get("tracks") or []
    if provider == "podcast":
        raw_items = sort_podcast_episodes_latest(raw_items)
    return {
        "ok": True,
        "provider": provider,
        "album": aid[:200],
        "tracks": normalize_tracks(raw_items),
    }


def save_search_cache(provider, query, raw_items):
    try:
        cpath = os.path.join(CACHE_DIR, "search-last.json")
        atomic_write_json(cpath, {"provider": provider, "query": query, "items": raw_items[:80]})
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
        artist_rows, artist_cache = build_spotify_artist_matches(albums, q)
        if artist_cache:
            save_spotify_artist_cache(artist_cache)
        raw = tracks[:18] + albums[:15]
        save_search_cache(provider, q, raw)
        return {
            "ok": True,
            "provider": provider,
            "query": q,
            "items": artist_rows + normalize_search_items(raw, provider),
        }

    if provider == "navidrome":
        artist_rows = []
        try:
            q_low = q.lower()
            nav_artists = fetch_artists("navidrome", refresh=False).get("artists") or []
            matched = []
            for a in nav_artists:
                if not isinstance(a, dict):
                    continue
                score = match_score(a.get("name"), q_low)
                if score > 0:
                    matched.append((score, a))
            matched.sort(key=lambda pair: (-pair[0], str(pair[1].get("name") or "").lower()))
            for _, a in matched[:5]:
                artist_rows.append({
                    "kind": "artist",
                    "id": str(a.get("id") or "")[:200],
                    "name": clean(a.get("name") or "", 90),
                    "count": int(a.get("count")) if isinstance(a.get("count"), (int, float)) else -1,
                    "artUrl": clean_art_url(a.get("artUrl") or ""),
                    "provider": "navidrome",
                    "source": "navidrome",
                })
        except Exception:
            pass

        res = remote_call(
            "provider.search",
            {"provider": "navidrome", "query": q, "limit": 30},
            timeout=20,
        )
        raw = [t for t in (res.get("items") or res.get("tracks") or [])[:60] if isinstance(t, dict)]
        save_search_cache("navidrome", q, raw)
        return {
            "ok": True,
            "provider": "navidrome",
            "query": q,
            "items": artist_rows + normalize_search_items(raw, "navidrome"),
        }

    if provider == "podcast":
        rss_items = []
        sp_episodes = []
        yt_cards = []
        yt_ep_cache = {}
        sp_signed = spotify_signed_in()

        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
            rss_fut = pool.submit(remote_call, "provider.search", {"provider": "podcast", "query": q, "limit": 15}, 20)
            yt_fut = pool.submit(search_youtube_podcast_shows, q)
            sp_fut = pool.submit(fetch_spotify_search_pages, q, True) if sp_signed else None

            try:
                rss_res = rss_fut.result()
                rss_items = [t for t in (rss_res.get("items") or rss_res.get("tracks") or [])[:15] if isinstance(t, dict)]
            except Exception:
                rss_items = []

            try:
                yt_cards, yt_ep_cache = yt_fut.result()
            except Exception:
                yt_cards, yt_ep_cache = [], {}

            if sp_fut is not None:
                try:
                    _, _, sp_episodes = sp_fut.result()
                except Exception:
                    sp_episodes = []

        # Pick best show/creator label from top matching RSS show if available
        best_show_name = q.title()
        best_host = ""
        best_rss_art = ""
        if rss_items:
            top_rss = rss_items[0]
            cand_title = clean(top_rss.get("title") or top_rss.get("name") or "", 95)
            cand_host = clean(top_rss.get("artist") or "", 70)
            if cand_title:
                best_show_name = cand_title
            if cand_host:
                best_host = cand_host
            best_rss_art = clean_art_url(top_rss.get("album_art_url") or "")

        cards = []
        if sp_episodes:
            sp_sid = f"{SPOTIFY_PODCAST_PREFIX}{q}"[:240]
            save_podcast_show_episodes(sp_sid, sp_episodes)
            sp_art = ""
            for ep in sp_episodes:
                sp_art = clean_art_url(ep.get("album_art_url") or "")
                if sp_art:
                    break
            sp_creator = best_host or best_show_name
            cards.append({
                "_podcastCard": True,
                "kind": "album",
                "id": sp_sid,
                "name": best_show_name,
                "artist": f"{sp_creator} · Spotify" if best_host else "Spotify Podcast",
                "sortArtist": sp_creator,
                "year": 0,
                "count": len(sp_episodes),
                "artUrl": sp_art or best_rss_art,
                "provider": "podcast",
                "source": "spotify",
            })

        yt_raw_episodes = []
        for yt_sid, yt_eps in yt_ep_cache.items():
            save_podcast_show_episodes(yt_sid, yt_eps)
            yt_raw_episodes.extend(yt_eps)
        cards.extend(yt_cards[:2])

        for t in rss_items[:6]:
            meta = t.get("provider_meta") if isinstance(t.get("provider_meta"), dict) else {}
            feed_id = str(meta.get("albumID") or t.get("path") or "")[:200]
            title = clean(t.get("title") or t.get("name") or "", 95)
            if not feed_id or not title:
                continue
            host = clean(t.get("artist") or "", 70)
            cards.append({
                "_podcastCard": True,
                "kind": "album",
                "id": feed_id,
                "name": title,
                "artist": f"{host} · RSS" if host else "RSS Podcast",
                "sortArtist": host or title,
                "year": 0,
                "count": -1,
                "artUrl": clean_art_url(t.get("album_art_url") or ""),
                "provider": "podcast",
                "source": "podcast",
            })

        # Append individual matching episodes (Spotify + YouTube) right below the show cards
        cache_entries = list(cards)
        public_items = []
        for idx, card in enumerate(cards):
            entry = {k: v for k, v in card.items() if k != "_podcastCard"}
            entry["index"] = idx
            public_items.append(entry)

        seen_ep_paths = set()
        for ep in sp_episodes[:12]:
            if not isinstance(ep, dict):
                continue
            ep_path = str(ep.get("path") or "")
            if ep_path and ep_path in seen_ep_paths:
                continue
            if ep_path:
                seen_ep_paths.add(ep_path)
            ep_idx = len(cache_entries)
            cache_entries.append(strip_track_index(ep))
            ep_title = clean(ep.get("title") or ep.get("name") or "", 100)
            ep_artist = clean(ep.get("artist") or "", 70)
            public_items.append({
                "kind": "track",
                "index": ep_idx,
                "id": ep_path[:300],
                "title": ep_title or f"Episode {ep_idx + 1}",
                "artist": f"{ep_artist} · Spotify" if ep_artist else "Spotify Episode",
                "album": clean(ep.get("album") or "", 80),
                "artUrl": clean_art_url(ep.get("album_art_url") or ep.get("cover_art_url") or ""),
                "duration": fmt_dur(ep.get("duration") or ep.get("duration_secs")),
                "provider": "podcast",
                "source": "spotify",
            })

        for ep in yt_raw_episodes[:12]:
            if not isinstance(ep, dict):
                continue
            ep_path = str(ep.get("path") or "")
            if ep_path and ep_path in seen_ep_paths:
                continue
            if ep_path:
                seen_ep_paths.add(ep_path)
            ep_idx = len(cache_entries)
            cache_entries.append(strip_track_index(ep))
            ep_title = clean(ep.get("title") or ep.get("name") or "", 100)
            ep_artist = clean(ep.get("artist") or "", 70)
            public_items.append({
                "kind": "track",
                "index": ep_idx,
                "id": ep_path[:300],
                "title": ep_title or f"Episode {ep_idx + 1}",
                "artist": f"{ep_artist} · YouTube" if ep_artist else "YouTube Episode",
                "album": "",
                "artUrl": clean_art_url(ep.get("album_art_url") or "") or youtube_thumb_url(ep_path),
                "duration": fmt_dur(ep.get("duration") or ep.get("duration_secs")),
                "provider": "podcast",
                "source": "youtube",
            })

        save_search_cache("podcast", q, cache_entries)
        return {
            "ok": True,
            "provider": "podcast",
            "query": q,
            "spotifyIncluded": len(sp_episodes) > 0,
            "youtubeIncluded": len(yt_cards) > 0,
            "items": public_items,
        }

    if provider in YT_PROVIDERS:
        artist_rows = []
        raw = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            yt_fut = pool.submit(remote_call, "provider.search", {"provider": provider, "query": q, "limit": 30}, 20)
            art_fut = pool.submit(build_yt_artist_matches, q, provider)
            res = yt_fut.result()
            raw = [t for t in (res.get("items") or res.get("tracks") or [])[:60] if isinstance(t, dict)]
            try:
                artist_rows, yt_artist_cache = art_fut.result()
                if yt_artist_cache:
                    save_json_map_cache("yt-artists.json", yt_artist_cache, max_keys=40)
            except Exception:
                artist_rows = []
        save_search_cache(provider, q, raw)
        return {
            "ok": True,
            "provider": provider,
            "query": q,
            "items": artist_rows + normalize_search_items(raw, provider),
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
    ctx = load_context_state()
    ck = canonical_track_key(raw)
    if ctx.get("active"):
        q_before = remote_call("queue.list", {"limit": 200}, timeout=5)
        cur_idx = int(q_before.get("index") if q_before.get("index") is not None else -1)
        before_items = [x for x in (q_before.get("items") or q_before.get("tracks") or []) if isinstance(x, dict)]
        remote_call("queue.add", {"tracks": [strip_track_index(raw)], "next": True}, timeout=12)
        if not play_next and cur_idx >= 0 and ctx.get("explicitKeys"):
            exp_set = set(ctx["explicitKeys"])
            upcoming_exp = 0
            for i in range(cur_idx + 1, len(before_items)):
                if canonical_track_key(before_items[i]) in exp_set:
                    upcoming_exp += 1
                else:
                    break
            if upcoming_exp > 0:
                try:
                    remote_call("queue.move", {"from": cur_idx + 1, "to": cur_idx + 1 + upcoming_exp}, timeout=6)
                except Exception:
                    pass
        if ck:
            exp_list = list(ctx.get("explicitKeys") or [])
            if play_next:
                exp_list.insert(0, ck)
            else:
                exp_list.append(ck)
            ctx["explicitKeys"] = exp_list[:500]
            save_context_state(ctx)
    elif raw_path and raw_path == prev_qp and not play_next:
        save_quickplay_path("")
    else:
        add_params = {"tracks": [strip_track_index(raw)]}
        if play_next:
            add_params["next"] = True
        remote_call("queue.add", add_params, timeout=12)
    snap = build_snapshot()
    snap["addedTitle"] = clean(raw.get("title") or raw.get("name") or "", 90)
    return snap


def enqueue_raw_tracks(raw_items):
    clean_items = [strip_track_index(t) for t in (raw_items or [])[:200] if isinstance(t, dict)]
    if not clean_items:
        raise RuntimeError("No tracks to add")
    ctx = load_context_state()
    remote_call("queue.add", {"tracks": clean_items}, timeout=15)
    if ctx.get("active"):
        exp_list = list(ctx.get("explicitKeys") or [])
        for t in clean_items:
            ck = canonical_track_key(t)
            if ck:
                exp_list.append(ck)
        ctx["explicitKeys"] = exp_list[:500]
        save_context_state(ctx)
    snap = build_snapshot()
    snap["addedCount"] = len(clean_items)
    return snap


def load_playback_context(context_id, raw_tracks, start_index=0):
    ensure_running()
    clean_items = [strip_track_index(t) for t in (raw_tracks or [])[:200] if isinstance(t, dict)]
    if not clean_items:
        raise RuntimeError("No tracks to play")
    start_idx = max(0, min(len(clean_items) - 1, int(start_index or 0)))
    target_key = canonical_track_key(clean_items[start_idx])

    # Fast path: if this exact playlist/album is already the active context, jump straight to the clicked song
    ctx = load_context_state()
    if ctx.get("active") and ctx.get("contextId") == context_id and target_key:
        try:
            q_res = remote_call("queue.list", {"limit": 250}, timeout=5)
            q_items = q_res.get("items") or q_res.get("tracks") or []
            for i, item in enumerate(q_items):
                if isinstance(item, dict) and canonical_track_key(item) == target_key:
                    item_idx = int(item.get("index")) if item.get("index") is not None else i
                    save_quickplay_path("")
                    remote_call("queue.play", {"index": item_idx}, timeout=8)
                    snap = build_snapshot()
                    if snap.get("state") != "playing":
                        try:
                            remote_call("player.play", {}, timeout=5)
                            snap = build_snapshot()
                        except Exception:
                            pass
                    return snap
        except Exception:
            pass

    save_quickplay_path("")
    remote_call("queue.clear", {}, timeout=8)
    if start_idx == 0:
        remote_call("queue.add", {"tracks": clean_items, "play": True}, timeout=20)
    else:
        remote_call("queue.add", {"tracks": clean_items}, timeout=20)
        remote_call("queue.play", {"index": start_idx}, timeout=8)

    save_context_state({
        "active": True,
        "contextId": str(context_id)[:240],
        "contextKeys": [canonical_track_key(t) for t in clean_items if canonical_track_key(t)],
        "explicitKeys": [],
    })
    snap = build_snapshot()
    if snap.get("state") != "playing":
        try:
            remote_call("player.play", {}, timeout=5)
            snap = build_snapshot()
        except Exception:
            pass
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
    raw_items = [t for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict)]
    return enqueue_raw_tracks(raw_items)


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
        elif cmd == "progress":
            out = fetch_progress()
        elif cmd == "seek":
            if len(args) < 2:
                raise RuntimeError("usage: seek <seconds>")
            out = seek_position(float(args[1]))
        elif cmd == "seek-delta":
            if len(args) < 2:
                raise RuntimeError("usage: seek-delta <delta_seconds>")
            out = seek_delta(float(args[1]))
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
        elif cmd == "create-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: create-playlist <provider> <name>")
            out = create_playlist(args[1], args[2])
        elif cmd == "delete-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: delete-playlist <provider> <playlist_id>")
            out = delete_playlist(args[1], args[2])
        elif cmd == "add-to-playlist":
            if len(args) < 7:
                raise RuntimeError("usage: add-to-playlist <target_provider> <target_playlist_id> <source_kind> <source_provider> <source_ref> <index>")
            out = add_track_to_playlist(args[1], args[2], args[3], args[4], args[5], int(args[6]))
        elif cmd == "remove-from-playlist":
            if len(args) < 4:
                raise RuntimeError("usage: remove-from-playlist <provider> <playlist_id> <index>")
            out = remove_track_from_playlist(args[1], args[2], int(args[3]))
        elif cmd == "hide-track":
            if len(args) < 4:
                raise RuntimeError("usage: hide-track <provider> <playlist_id> <track_key>")
            out = hide_playlist_track(args[1], args[2], args[3])
        elif cmd == "unhide-track":
            if len(args) < 4:
                raise RuntimeError("usage: unhide-track <provider> <playlist_id> <track_key>")
            out = unhide_playlist_track(args[1], args[2], args[3])
        elif cmd == "unhide-all":
            if len(args) < 3:
                raise RuntimeError("usage: unhide-all <provider> <playlist_id>")
            out = unhide_all_playlist_tracks(args[1], args[2])
        elif cmd == "hide-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: hide-playlist <provider> <playlist_id>")
            out = hide_playlist(args[1], args[2])
        elif cmd == "unhide-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: unhide-playlist <provider> <playlist_id>")
            out = unhide_playlist(args[1], args[2])
        elif cmd == "unhide-all-playlists":
            if len(args) < 2:
                raise RuntimeError("usage: unhide-all-playlists <provider>")
            out = unhide_all_playlists(args[1])
        elif cmd == "hydrate-playlist-art":
            if len(args) < 2:
                raise RuntimeError("usage: hydrate-playlist-art <provider> [limit]")
            lim = int(args[2]) if len(args) >= 3 else 12
            out = hydrate_playlist_art(args[1], lim)
        elif cmd == "connect-ytmusic":
            if len(args) < 2:
                raise RuntimeError("usage: connect-ytmusic <cookies_from>")
            out = connect_ytmusic_browser(args[1])
        elif cmd == "connect-navidrome":
            if len(args) != 3:
                raise RuntimeError("usage: connect-navidrome <url> <user> (password via stdin)")
            raw_stdin = sys.stdin.readline(8192)
            if not raw_stdin:
                raise RuntimeError("Password must be provided via stdin")
            try:
                secret_obj = json.loads(raw_stdin)
            except ValueError as exc:
                raise RuntimeError("Invalid credentials payload on stdin") from exc
            if not isinstance(secret_obj, dict) or not isinstance(secret_obj.get("password"), str):
                raise RuntimeError("Password missing in stdin payload")
            out = connect_navidrome_account(args[1], args[2], secret_obj["password"])
        elif cmd == "launch-setup":
            target = args[1] if len(args) >= 2 else "setup"
            out = launch_setup_wizard(target)
        elif cmd == "open-service-login":
            if len(args) < 2:
                raise RuntimeError("usage: open-service-login <ytmusic|spotify>")
            out = open_service_login_page(args[1])
        elif cmd == "launch-agent-setup":
            svc = args[1] if len(args) >= 2 else "all"
            agent_id = args[2] if len(args) >= 3 else ""
            out = launch_agent_setup(svc, agent_id)
        elif cmd == "copy-agent-prompt":
            svc = args[1] if len(args) >= 2 else "all"
            out = copy_agent_prompt(svc)
        elif cmd == "set-playlist-sort":
            if len(args) < 3:
                raise RuntimeError("usage: set-playlist-sort <provider> <default|name_asc|name_desc|custom>")
            out = set_playlist_sort_mode(args[1], args[2])
        elif cmd == "set-playlist-order":
            if len(args) < 3:
                raise RuntimeError("usage: set-playlist-order <provider> <json_id_list>")
            try:
                ids = json.loads(args[2])
            except ValueError as exc:
                raise RuntimeError("Invalid playlist order JSON") from exc
            if not isinstance(ids, list):
                raise RuntimeError("Playlist order must be a JSON list")
            out = set_playlist_custom_order(args[1], ids)
        elif cmd == "reset-playlist-order":
            if len(args) < 2:
                raise RuntimeError("usage: reset-playlist-order <provider>")
            out = reset_playlist_custom_order(args[1])
        elif cmd == "open-video":
            if len(args) < 2:
                raise RuntimeError("usage: open-video <current|queue|playlist|album|search|saved|collection> ...")
            mode = args[1]
            if mode == "current":
                out = launch_video_for_track(None)
            elif mode == "queue":
                if len(args) < 3:
                    raise RuntimeError("usage: open-video queue <index>")
                ensure_running()
                q_res = remote_call("queue.list", {"limit": 500}, timeout=5)
                q_items = q_res.get("items") or q_res.get("tracks") or []
                idx = int(args[2])
                raw_tr = None
                for i, item in enumerate(q_items):
                    if isinstance(item, dict) and (item.get("index") == idx or (item.get("index") is None and i == idx)):
                        raw_tr = item
                        break
                if raw_tr is None and 0 <= idx < len(q_items):
                    raw_tr = q_items[idx]
                if not isinstance(raw_tr, dict):
                    raise RuntimeError("Queued track not found")
                out = launch_video_for_track(raw_tr)
            elif mode == "playlist":
                if len(args) < 5:
                    raise RuntimeError("usage: open-video playlist <provider> <playlist_id> <index>")
                prov = validate_provider(args[2])
                pid = str(args[3])
                idx = int(args[4])
                if pid.startswith(LOCAL_YT_PREFIX):
                    pl = find_yt_playlist(pid)
                    if not (0 <= idx < len(pl["tracks"])):
                        raise RuntimeError("Track not found")
                    raw_tr = pl["tracks"][idx]
                else:
                    raw_tr = fetch_raw_track("provider.tracks", {"provider": prov, "playlist": pid}, idx)
                out = launch_video_for_track(raw_tr, prefer_ytmusic=(prov == "ytmusic"))
            elif mode == "album":
                if len(args) < 5:
                    raise RuntimeError("usage: open-video album <provider> <album_id> <index>")
                prov = validate_provider(args[2])
                aid = str(args[3])
                idx = int(args[4])
                if aid.startswith(SPOTIFY_PODCAST_PREFIX) or aid.startswith(YT_PODCAST_PREFIX):
                    eps = fetch_podcast_show_raw_episodes(aid)
                    if not (0 <= idx < len(eps)):
                        raise RuntimeError("Episode not found")
                    raw_ep = eps[idx]
                elif aid.startswith(YT_ALBUM_PREFIX):
                    tracks = fetch_yt_album_tracklist(prov, aid)
                    if not (0 <= idx < len(tracks)):
                        raise RuntimeError("Track not found")
                    raw_ep = resolve_yt_album_raw_track(prov, tracks[idx])
                else:
                    raw_ep = fetch_raw_track("provider.album_tracks", {"provider": prov, "album": aid}, idx)
                out = launch_video_for_track(raw_ep, prefer_ytmusic=(prov == "ytmusic"))
            elif mode == "search":
                if len(args) < 5:
                    raise RuntimeError("usage: open-video search <provider> <query> <index>")
                prov = validate_provider(args[2])
                raw_ep = load_search_raw_item(prov, clean(args[3], 120), int(args[4]))
                out = launch_video_for_track(raw_ep, prefer_ytmusic=(prov == "ytmusic"))
            elif mode == "saved":
                if len(args) < 3:
                    raise RuntimeError("usage: open-video saved <podcast_id>")
                out = launch_video_for_track(find_saved_podcast_raw(args[2]))
            elif mode == "collection":
                if len(args) < 5:
                    raise RuntimeError("usage: open-video collection <provider> <album|playlist> <id>")
                out = launch_collection_source(args[2], args[3], args[4])
            else:
                raise RuntimeError(f"Unsupported open-video mode: {mode}")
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
            rm_idx = int(args[1])
            ctx = load_context_state()
            if ctx.get("active") and ctx.get("explicitKeys"):
                try:
                    q_res = remote_call("queue.list", {"limit": 250}, timeout=5)
                    q_items = q_res.get("items") or q_res.get("tracks") or []
                    for i, item in enumerate(q_items):
                        item_idx = int(item.get("index")) if isinstance(item, dict) and item.get("index") is not None else i
                        if item_idx == rm_idx and isinstance(item, dict):
                            ck = canonical_track_key(item)
                            exp = list(ctx["explicitKeys"])
                            if ck in exp:
                                exp.remove(ck)
                                ctx["explicitKeys"] = exp
                                save_context_state(ctx)
                            break
                except Exception:
                    pass
            remote_call("queue.remove", {"index": rm_idx}, timeout=8)
            out = build_snapshot()
        elif cmd == "clear-queue":
            ensure_running()
            ctx = load_context_state()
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

            if ctx.get("active"):
                exp_rem = {}
                for k in (ctx.get("explicitKeys") or []):
                    exp_rem[k] = exp_rem.get(k, 0) + 1
                to_remove = []
                for i, item in enumerate(raw_items):
                    if not isinstance(item, dict):
                        continue
                    item_idx = int(item.get("index")) if item.get("index") is not None else i
                    if state_str == "playing" and item_idx == cur_idx:
                        continue
                    ck = canonical_track_key(item)
                    if ck and exp_rem.get(ck, 0) > 0:
                        exp_rem[ck] -= 1
                        to_remove.append(item_idx)
                for rm_idx in sorted(to_remove, reverse=True):
                    remote_call("queue.remove", {"index": rm_idx}, timeout=6)
                ctx["explicitKeys"] = []
                save_context_state(ctx)
            elif state_str == "playing" and 0 <= cur_idx < len(raw_items):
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
            prov = validate_provider(args[1])
            pid = str(args[2])
            idx = int(args[3])
            hidden_set = get_hidden_set(prov, pid)
            if pid.startswith(LOCAL_YT_PREFIX):
                ensure_running()
                pl = find_yt_playlist(pid)
                all_raw = [t for t in pl["tracks"][:200] if isinstance(t, dict)]
            else:
                ensure_running()
                res = remote_call("provider.tracks", {"provider": prov, "playlist": pid, "limit": 200}, timeout=15)
                all_raw = [t for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict)]
            if not (0 <= idx < len(all_raw)):
                raise RuntimeError("Track not found")
            clicked_raw = all_raw[idx]
            visible_raw = []
            start_idx = 0
            for i, tr in enumerate(all_raw):
                if i == idx:
                    start_idx = len(visible_raw)
                    visible_raw.append(tr)
                elif track_identity_key(tr, None) not in hidden_set:
                    visible_raw.append(tr)
            out = load_playback_context(f"playlist:{prov}:{pid}", visible_raw, start_idx)
            top_art = record_playlist_play(prov, pid, clicked_raw)
            if top_art:
                out["playlistArtUpdate"] = {"provider": prov, "id": pid, "artUrl": top_art}
        elif cmd == "play-album-track":
            if len(args) < 4:
                raise RuntimeError("usage: play-album-track <provider> <album_id> <index>")
            prov = validate_provider(args[1])
            aid = str(args[2])
            idx = int(args[3])
            if aid.startswith(SPOTIFY_PODCAST_PREFIX) or aid.startswith(YT_PODCAST_PREFIX):
                ensure_running()
                eps = fetch_podcast_show_raw_episodes(aid)[:100]
                if not (0 <= idx < len(eps)):
                    raise RuntimeError("Episode not found")
                out = load_playback_context(f"album:{prov}:{aid}", eps, idx)
            elif aid.startswith(YT_ALBUM_PREFIX):
                ensure_running()
                tracks = fetch_yt_album_tracklist(prov, aid)
                if not (0 <= idx < len(tracks)):
                    raise RuntimeError("Track not found")
                out = play_raw_track(resolve_yt_album_raw_track(prov, tracks[idx]))
            else:
                ensure_running()
                res = remote_call("provider.album_tracks", {"provider": prov, "album": aid, "limit": 200}, timeout=15)
                all_raw = [t for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict)]
                if prov == "podcast":
                    all_raw = sort_podcast_episodes_latest(all_raw)
                if not (0 <= idx < len(all_raw)):
                    raise RuntimeError("Track not found")
                out = load_playback_context(f"album:{prov}:{aid}", all_raw, idx)
        elif cmd == "enqueue-playlist-track":
            if len(args) < 4:
                raise RuntimeError("usage: enqueue-playlist-track <provider> <playlist_id> <index> [--next]")
            if str(args[2]).startswith(LOCAL_YT_PREFIX):
                ensure_running()
                pl = find_yt_playlist(args[2])
                idx = int(args[3])
                if not (0 <= idx < len(pl["tracks"])):
                    raise RuntimeError("Track not found")
                out = enqueue_raw_track(pl["tracks"][idx], play_next=("--next" in args[4:]))
            else:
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
            aid = str(args[2])
            if aid.startswith(SPOTIFY_PODCAST_PREFIX) or aid.startswith(YT_PODCAST_PREFIX):
                ensure_running()
                eps = fetch_podcast_show_raw_episodes(aid)
                idx = int(args[3])
                if not (0 <= idx < len(eps)):
                    raise RuntimeError("Episode not found")
                out = enqueue_raw_track(eps[idx], play_next=("--next" in args[4:]))
            elif aid.startswith(YT_ALBUM_PREFIX):
                prov = validate_provider(args[1])
                ensure_running()
                tracks = fetch_yt_album_tracklist(prov, aid)
                idx = int(args[3])
                if not (0 <= idx < len(tracks)):
                    raise RuntimeError("Track not found")
                out = enqueue_raw_track(resolve_yt_album_raw_track(prov, tracks[idx]), play_next=("--next" in args[4:]))
            else:
                out = enqueue_single_track(
                    args[1],
                    "provider.album_tracks",
                    {"provider": validate_provider(args[1]), "album": aid},
                    int(args[3]),
                    play_next=("--next" in args[4:]),
                )
        elif cmd == "enqueue-playlist":
            if len(args) < 3:
                raise RuntimeError("usage: enqueue-playlist <provider> <playlist_id>")
            prov = validate_provider(args[1])
            pid = str(args[2])
            hidden_set = get_hidden_set(prov, pid)
            if pid.startswith(LOCAL_YT_PREFIX):
                ensure_running()
                pl = find_yt_playlist(pid)
                raw_items = [t for t in pl["tracks"][:200] if isinstance(t, dict) and track_identity_key(t, None) not in hidden_set]
                out = enqueue_raw_tracks(raw_items)
            elif hidden_set:
                ensure_running()
                res = remote_call("provider.tracks", {"provider": prov, "playlist": pid, "limit": 200}, timeout=15)
                raw_items = [t for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict) and track_identity_key(t, None) not in hidden_set]
                if not raw_items:
                    raise RuntimeError("No visible tracks to add")
                out = enqueue_raw_tracks(raw_items)
            else:
                out = enqueue_collection(
                    prov,
                    "provider.tracks",
                    {"provider": prov, "playlist": pid},
                )
        elif cmd == "enqueue-album":
            if len(args) < 3:
                raise RuntimeError("usage: enqueue-album <provider> <album_id>")
            aid = str(args[2])
            if aid.startswith(SPOTIFY_PODCAST_PREFIX) or aid.startswith(YT_PODCAST_PREFIX):
                ensure_running()
                raw_items = fetch_podcast_show_raw_episodes(aid)[:50]
                if not raw_items:
                    raise RuntimeError("No episodes to add")
                out = enqueue_raw_tracks(raw_items)
            elif aid.startswith(YT_ALBUM_PREFIX):
                prov = validate_provider(args[1])
                ensure_running()
                raw_items = resolve_yt_album_tracks_batch(prov, aid)
                out = enqueue_raw_tracks(raw_items)
            else:
                out = enqueue_collection(
                    args[1],
                    "provider.album_tracks",
                    {"provider": validate_provider(args[1]), "album": aid},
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
            prov = validate_provider(args[1])
            pid = str(args[2])
            start_idx = int(args[3]) if len(args) >= 4 and args[3] != "" else 0
            hidden_set = get_hidden_set(prov, pid)
            if pid.startswith(LOCAL_YT_PREFIX):
                ensure_running()
                pl = find_yt_playlist(pid)
                raw_items = [t for t in pl["tracks"][:200] if isinstance(t, dict) and track_identity_key(t, None) not in hidden_set]
            else:
                ensure_running()
                res = remote_call("provider.tracks", {"provider": prov, "playlist": pid, "limit": 200}, timeout=15)
                raw_items = [t for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict) and track_identity_key(t, None) not in hidden_set]
            if not raw_items:
                raise RuntimeError("No visible tracks to play")
            out = load_playback_context(f"playlist:{prov}:{pid}", raw_items, start_idx)
            top_art = record_playlist_play(prov, pid, raw_items[max(0, min(len(raw_items) - 1, start_idx))])
            if top_art:
                out["playlistArtUpdate"] = {"provider": prov, "id": pid, "artUrl": top_art}
        elif cmd == "play-album":
            if len(args) < 3:
                raise RuntimeError("usage: play-album <provider> <album_id> [index]")
            prov = validate_provider(args[1])
            aid = str(args[2])
            start_idx = int(args[3]) if len(args) >= 4 and args[3] != "" else 0
            if aid.startswith(SPOTIFY_PODCAST_PREFIX) or aid.startswith(YT_PODCAST_PREFIX):
                ensure_running()
                raw_items = fetch_podcast_show_raw_episodes(aid)[:100]
                if not raw_items:
                    raise RuntimeError("No episodes to play")
                out = load_playback_context(f"album:{prov}:{aid}", raw_items, start_idx)
            elif aid.startswith(YT_ALBUM_PREFIX):
                ensure_running()
                raw_items = resolve_yt_album_tracks_batch(prov, aid)
                out = load_playback_context(f"album:{prov}:{aid}", raw_items, start_idx)
            else:
                ensure_running()
                res = remote_call("provider.album_tracks", {"provider": prov, "album": aid, "limit": 200}, timeout=15)
                raw_items = [t for t in (res.get("items") or res.get("tracks") or [])[:200] if isinstance(t, dict)]
                if prov == "podcast":
                    raw_items = sort_podcast_episodes_latest(raw_items)
                if not raw_items:
                    raise RuntimeError("No tracks to play")
                out = load_playback_context(f"album:{prov}:{aid}", raw_items, start_idx)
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
            sync_res = sync_saved_hotkey()
            prefs = sync_res.get("uiPrefs", load_ui_prefs())
            out = {
                "ok": True,
                "visualizer": active,
                "visualizers": names,
                "popupScale": prefs.get("popupScale", ""),
                "uiPrefs": prefs,
                "mainMonitor": sync_res.get("mainMonitor", ""),
            }
            if sync_res.get("hotkeyConflict"):
                out["hotkeyConflict"] = sync_res["hotkeyConflict"]
        elif cmd == "sync-hotkey":
            out = sync_saved_hotkey()
        elif cmd == "main-monitor":
            out = {"ok": True, "mainMonitor": detect_main_monitor()}
        elif cmd == "set-popup-scale":
            if len(args) < 2:
                raise RuntimeError("usage: set-popup-scale <auto|compact|normal|large>")
            out = save_popup_scale(args[1])
        elif cmd == "set-ui-pref":
            if len(args) < 3:
                raise RuntimeError("usage: set-ui-pref <key> <value>")
            out = save_ui_pref(args[1], args[2])
        elif cmd == "clear-cache":
            out = clear_all_caches()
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
