#!/usr/bin/env python3
"""Destination-validated, transfer-capped local artwork cache for Omarchy Cliamp plugin.

All remote and local player-provided artwork URLs are validated against a strict
destination policy, fetched with hard byte-size and time caps, verified by image
magic bytes, and stored with 0600 permissions inside the plugin's private artwork
cache directory. QML Image elements only ever load verified files from this cache.
"""

import concurrent.futures
import hashlib
import http.client
import ipaddress
import json
import os
import re
import socket
import ssl
import stat
import struct
import sys
import tempfile
import time
import tomllib
import urllib.parse

HOME = os.path.expanduser("~")
CLIAMP_CONFIG_FILE = os.path.join(HOME, ".config", "cliamp", "config.toml")
ART_CACHE_DIR = os.path.join(HOME, ".cache", "omarchy", "cliamp-popup", "art")

MAX_URL_LENGTH = 2048
MAX_ART_BYTES = 2 * 1024 * 1024  # 2 MiB hard transfer cap per artwork image
MAX_ART_DIM = 2048  # Max decoded width or height in pixels
MAX_ART_PIXELS = 4 * 1024 * 1024  # Max decoded pixel count (~16 MiB RGBA ceiling)
CONNECT_TIMEOUT = 4.0
TOTAL_TIMEOUT = 6.0
MAX_REDIRECTS = 3
MAX_BATCH_URLS = 40
MAX_STDIN_BYTES = 131072
MAX_CACHE_FILES = 250
MAX_CACHE_BYTES = 40 * 1024 * 1024  # 40 MiB total on-disk artwork cache cap

VALID_EXTS = ("jpg", "png", "webp", "gif")
CACHE_NAME_RE = re.compile(r"^[0-9a-f]{32}\.(?:jpg|png|webp|gif)$")
HOST_RE = re.compile(r"^[a-z0-9](?:[a-z0-9.-]{0,251}[a-z0-9])?$")
CTRL_RE = re.compile(r"[\x00-\x1f\x7f]")

# Explicit HTTPS artwork CDN allowlist for music/media providers.
ALLOWED_EXACT_HOSTS = frozenset({
    "coverartarchive.org",
    "resources.tidal.com",
    "lastfm.freetls.fastly.net",
    "somafm.com",
})

ALLOWED_HOST_SUFFIXES = (
    ".scdn.co",
    ".spotifycdn.com",
    ".ytimg.com",
    ".ggpht.com",
    ".mzstatic.com",
    ".sndcdn.com",
    ".bcbits.com",
    ".dzcdn.net",
    ".somafm.com",
    ".archive.org",
)

ALLOWED_HOST_PATTERNS = (
    re.compile(r"^(?:lh[3-6]|yt[3-4])\.googleusercontent\.com$"),
)

NAVIDROME_ART_PATH_PREFIXES = (
    "/rest/getCoverArt",
    "/share/img/",
)

USER_AGENT = "omarchy-cliamp/1.2"


def atomic_write_bytes(path, data, mode=0o600):
    """Atomically write bytes to path using an unpredictable 0600 staging file."""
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
        fh = os.fdopen(fd, "wb")
        fd_owned = False
        with fh:
            fh.write(data)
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


_JPEG_SOF_MARKERS = frozenset({
    0xC0, 0xC1, 0xC2, 0xC3,
    0xC5, 0xC6, 0xC7,
    0xC9, 0xCA, 0xCB,
    0xCD, 0xCE, 0xCF,
})


def detect_image_ext(data):
    """Identify supported raster image formats strictly from magic bytes (rejects SVG/HTML/text)."""
    if not data or len(data) < 12:
        return ""
    if data[:3] == b"\xff\xd8\xff":
        return "jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "png"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    return ""


def _parse_png_dims(data):
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    if struct.unpack(">I", data[8:12])[0] != 13 or data[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", data[16:24])


def _parse_gif_dims(data):
    if len(data) < 10 or data[:6] not in (b"GIF87a", b"GIF89a"):
        return None
    return struct.unpack("<HH", data[6:10])


def _parse_webp_dims(data):
    if len(data) < 20 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        return None
    chunk = data[12:16]
    if chunk == b"VP8 ":
        if len(data) < 30 or (data[20] & 1) != 0 or data[23:26] != b"\x9d\x01\x2a":
            return None
        w = struct.unpack("<H", data[26:28])[0] & 0x3FFF
        h = struct.unpack("<H", data[28:30])[0] & 0x3FFF
        return (w, h)
    if chunk == b"VP8L":
        if len(data) < 25 or data[20] != 0x2F:
            return None
        bits = struct.unpack("<I", data[21:25])[0]
        w = (bits & 0x3FFF) + 1
        h = ((bits >> 14) & 0x3FFF) + 1
        return (w, h)
    if chunk == b"VP8X":
        if len(data) < 30:
            return None
        w = 1 + int.from_bytes(data[24:27], "little")
        h = 1 + int.from_bytes(data[27:30], "little")
        return (w, h)
    return None


def _parse_jpeg_dims(data):
    n = len(data)
    if n < 4 or data[0] != 0xFF or data[1] != 0xD8:
        return None
    pos = 2
    dims = None
    while pos < n:
        if data[pos] != 0xFF:
            return None
        while pos < n and data[pos] == 0xFF:
            pos += 1
        if pos >= n:
            break
        marker = data[pos]
        pos += 1
        if marker in (0xD9, 0xDA):  # EOI or SOS
            break
        if marker in (0x00, 0x01) or (0xD0 <= marker <= 0xD8):
            continue
        if pos + 2 > n:
            return None
        seg_len = struct.unpack(">H", data[pos:pos + 2])[0]
        if seg_len < 2 or pos + seg_len > n:
            return None
        if marker in _JPEG_SOF_MARKERS:
            if seg_len < 7 or pos + 7 > n:
                return None
            h, w = struct.unpack(">HH", data[pos + 3:pos + 7])
            if dims is None:
                dims = (w, h)
            else:
                dims = (max(dims[0], w), max(dims[1], h))
        pos += seg_len
    return dims


def validate_image_bytes(data, max_dim=MAX_ART_DIM, max_pixels=MAX_ART_PIXELS):
    """Verify raster image format signature and bounded decoded pixel dimensions.

    Returns (ext, (width, height)) if valid and within limits, or ("", None).
    """
    ext = detect_image_ext(data)
    if not ext:
        return ("", None)
    if ext == "png":
        dims = _parse_png_dims(data)
    elif ext == "jpg":
        dims = _parse_jpeg_dims(data)
    elif ext == "gif":
        dims = _parse_gif_dims(data)
    elif ext == "webp":
        dims = _parse_webp_dims(data)
    else:
        dims = None
    if not dims:
        return ("", None)
    w, h = dims
    if w < 1 or h < 1 or w > max_dim or h > max_dim or (w * h) > max_pixels:
        return ("", None)
    return (ext, (w, h))


def _effective_port(scheme, port):
    if port is not None:
        return int(port)
    return 443 if scheme == "https" else 80


def get_configured_navidrome_origin(config_path=CLIAMP_CONFIG_FILE):
    """Return (scheme, hostname, port, base_path) for the user's configured Navidrome server, or None."""
    if not config_path or not os.path.isfile(config_path):
        return None
    try:
        with open(config_path, "rb") as fh:
            data = tomllib.load(fh)
    except (OSError, ValueError):
        return None
    nav = data.get("navidrome") if isinstance(data, dict) else None
    if not isinstance(nav, dict):
        return None
    raw_url = str(nav.get("url") or "").strip()
    if not raw_url or len(raw_url) > MAX_URL_LENGTH or CTRL_RE.search(raw_url):
        return None
    try:
        parsed = urllib.parse.urlsplit(raw_url)
        port = parsed.port
    except ValueError:
        return None
    scheme = (parsed.scheme or "").lower()
    host = (parsed.hostname or "").lower().rstrip(".")
    if scheme not in ("http", "https") or not host:
        return None
    base_path = (parsed.path or "").rstrip("/")
    return (scheme, host, _effective_port(scheme, port), base_path)


def is_allowed_cdn_host(hostname):
    host = str(hostname or "").strip().lower().rstrip(".")
    if not host or not HOST_RE.match(host):
        return False
    if host in ALLOWED_EXACT_HOSTS:
        return True
    for suffix in ALLOWED_HOST_SUFFIXES:
        if host.endswith(suffix) and len(host) > len(suffix):
            return True
    for pat in ALLOWED_HOST_PATTERNS:
        if pat.match(host):
            return True
    return False


def _matches_navidrome_origin(parsed, nav_origin):
    if not nav_origin:
        return False
    nav_scheme, nav_host, nav_port, nav_base = nav_origin
    scheme = (parsed.scheme or "").lower()
    host = (parsed.hostname or "").lower().rstrip(".")
    try:
        port = _effective_port(scheme, parsed.port)
    except ValueError:
        return False
    if scheme != nav_scheme or host != nav_host or port != nav_port:
        return False
    path = parsed.path or ""
    if nav_base and path.startswith(nav_base + "/"):
        rel = path[len(nav_base):]
    else:
        rel = path
    return any(rel.startswith(prefix) for prefix in NAVIDROME_ART_PATH_PREFIXES)


def _allowed_local_dirs():
    dirs = [
        ART_CACHE_DIR,
        os.path.join(HOME, ".cache"),
        os.path.join(HOME, "Music"),
    ]
    for env_key in ("XDG_CACHE_HOME", "XDG_MUSIC_DIR", "XDG_RUNTIME_DIR"):
        val = os.environ.get(env_key)
        if val:
            dirs.append(val)
    resolved = []
    for d in dirs:
        try:
            rd = os.path.realpath(d)
            if rd and rd not in resolved:
                resolved.append(rd)
        except OSError:
            pass
    return resolved


def _is_within_dir(path, directory):
    try:
        return os.path.commonpath([path, directory]) == directory
    except ValueError:
        return False


def _resolve_safe_local_file(parsed):
    if parsed.netloc not in ("", "localhost"):
        return ""
    raw_path = urllib.parse.unquote(parsed.path or "")
    if not raw_path or "\x00" in raw_path:
        return ""
    try:
        real = os.path.realpath(raw_path)
    except OSError:
        return ""
    if not any(_is_within_dir(real, d) for d in _allowed_local_dirs()):
        return ""
    try:
        st = os.stat(real)
    except OSError:
        return ""
    if not stat.S_ISREG(st.st_mode):
        return ""
    if st.st_uid != os.getuid():
        return ""
    if st.st_size <= 0 or st.st_size > MAX_ART_BYTES:
        return ""
    return real


def classify_art_url(url, nav_origin=None):
    """Validate url against the destination policy.

    Returns (kind, parsed) where kind is one of:
      - "local" (safe user-owned local file)
      - "navidrome" (explicitly configured Navidrome server artwork endpoint)
      - "cdn" (HTTPS allowlisted artwork CDN)
      - "" (rejected)
    """
    s = str(url or "").strip()
    if not s or len(s) > MAX_URL_LENGTH or CTRL_RE.search(s):
        return ("", None)
    try:
        parsed = urllib.parse.urlsplit(s)
    except ValueError:
        return ("", None)

    scheme = (parsed.scheme or "").lower()
    if scheme == "file":
        if parsed.username or parsed.password:
            return ("", None)
        if _resolve_safe_local_file(parsed):
            return ("local", parsed)
        return ("", None)

    if scheme not in ("http", "https"):
        return ("", None)
    if parsed.username or parsed.password:
        return ("", None)
    host = (parsed.hostname or "").lower().rstrip(".")
    if not host:
        return ("", None)
    try:
        port = parsed.port
    except ValueError:
        return ("", None)

    if _matches_navidrome_origin(parsed, nav_origin):
        return ("navidrome", parsed)

    if scheme == "https" and (port is None or port == 443) and is_allowed_cdn_host(host):
        return ("cdn", parsed)

    return ("", None)


def is_allowed_art_url(url, nav_origin=None):
    if nav_origin is None:
        nav_origin = get_configured_navidrome_origin()
    kind, _ = classify_art_url(url, nav_origin=nav_origin)
    return kind != ""


def is_global_ip(addr_str):
    """Return True only for globally routable unicast IP addresses (blocks private/loopback/link-local)."""
    try:
        ip = ipaddress.ip_address(addr_str)
    except ValueError:
        return False
    if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped is not None:
        ip = ip.ipv4_mapped
    return (
        ip.is_global
        and not ip.is_private
        and not ip.is_loopback
        and not ip.is_link_local
        and not ip.is_multicast
        and not ip.is_reserved
        and not ip.is_unspecified
    )


def resolve_public_ips(host, port):
    """Resolve host via DNS and verify EVERY returned IP is globally routable."""
    try:
        infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except OSError:
        return []
    ips = []
    for _fam, _type, _proto, _canon, sockaddr in infos:
        addr = sockaddr[0]
        if not is_global_ip(addr):
            return []
        if addr not in ips:
            ips.append(addr)
    return ips


class _PinnedHTTPSConnection(http.client.HTTPSConnection):
    """HTTPSConnection that connects strictly to a pre-validated IP while verifying TLS SNI for host."""

    def __init__(self, host, port, pinned_ip, timeout, context):
        super().__init__(host, port=port, timeout=timeout, context=context)
        self._pinned_ip = pinned_ip

    def connect(self):
        sock = socket.create_connection((self._pinned_ip, self.port), self.timeout)
        try:
            self.sock = self._context.wrap_socket(sock, server_hostname=self.host)
        except Exception:
            sock.close()
            raise


def _cache_key(url):
    return hashlib.sha256(url.encode("utf-8")).hexdigest()[:32]


def _lookup_cached_file(key):
    if not os.path.isdir(ART_CACHE_DIR):
        return ""
    for ext in VALID_EXTS:
        cand = os.path.join(ART_CACHE_DIR, f"{key}.{ext}")
        data = _read_safe_local_file(cand, max_bytes=MAX_ART_BYTES)
        if not data:
            continue
        parsed_ext, _dims = validate_image_bytes(data)
        if parsed_ext == ext:
            try:
                os.utime(cand, None)
            except OSError:
                pass
            return "file://" + cand
        try:
            os.remove(cand)
        except OSError:
            pass
    return ""


def _store_cached_bytes(key, data):
    ext, _dims = validate_image_bytes(data)
    if not ext:
        return ""
    os.makedirs(ART_CACHE_DIR, mode=0o700, exist_ok=True)
    dest = os.path.join(ART_CACHE_DIR, f"{key}.{ext}")
    atomic_write_bytes(dest, data, mode=0o600)
    prune_cache()
    return "file://" + dest


def prune_cache():
    """Bound disk cache size and file count by evicting oldest artwork files."""
    if not os.path.isdir(ART_CACHE_DIR):
        return
    entries = []
    total_bytes = 0
    try:
        for name in os.listdir(ART_CACHE_DIR):
            if not CACHE_NAME_RE.match(name):
                continue
            full = os.path.join(ART_CACHE_DIR, name)
            try:
                st = os.stat(full)
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode):
                continue
            entries.append((st.st_mtime, st.st_size, full))
            total_bytes += st.st_size
    except OSError:
        return

    if len(entries) <= MAX_CACHE_FILES and total_bytes <= MAX_CACHE_BYTES:
        return

    entries.sort(key=lambda item: item[0])
    count = len(entries)
    for _mtime, size, full in entries:
        if count <= MAX_CACHE_FILES and total_bytes <= MAX_CACHE_BYTES:
            break
        try:
            os.remove(full)
            count -= 1
            total_bytes -= size
        except OSError:
            pass


def clear_art_cache():
    removed = 0
    if not os.path.isdir(ART_CACHE_DIR):
        return removed
    try:
        for name in os.listdir(ART_CACHE_DIR):
            full = os.path.join(ART_CACHE_DIR, name)
            if os.path.isfile(full):
                try:
                    os.remove(full)
                    removed += 1
                except OSError:
                    pass
    except OSError:
        pass
    return removed


def _is_acceptable_content_type(ct_header):
    ct = str(ct_header or "").split(";", 1)[0].strip().lower()
    if not ct or ct == "application/octet-stream":
        return True
    if ct == "image/svg+xml":
        return False
    return ct.startswith("image/")


def _download_bounded(url, nav_origin, max_bytes=MAX_ART_BYTES, timeout=TOTAL_TIMEOUT):
    """Download an artwork URL with per-hop destination validation, IP pinning, and strict size/time caps."""
    deadline = time.monotonic() + timeout
    current_url = url
    ssl_ctx = ssl.create_default_context()

    for _hop in range(MAX_REDIRECTS + 1):
        remaining = deadline - time.monotonic()
        if remaining <= 0.1:
            return b""

        kind, parsed = classify_art_url(current_url, nav_origin=nav_origin)
        if kind not in ("cdn", "navidrome"):
            return b""

        scheme = parsed.scheme.lower()
        host = parsed.hostname.lower().rstrip(".")
        port = _effective_port(scheme, parsed.port)
        req_path = parsed.path or "/"
        if parsed.query:
            req_path = f"{req_path}?{parsed.query}"

        conn_timeout = min(CONNECT_TIMEOUT, remaining)
        conn = None
        try:
            if kind == "cdn":
                ips = resolve_public_ips(host, port)
                if not ips:
                    return b""
                conn = _PinnedHTTPSConnection(host, port, ips[0], timeout=conn_timeout, context=ssl_ctx)
            elif scheme == "https":
                conn = http.client.HTTPSConnection(host, port=port, timeout=conn_timeout, context=ssl_ctx)
            else:
                conn = http.client.HTTPConnection(host, port=port, timeout=conn_timeout)

            host_hdr = host if (
                (scheme == "https" and port == 443) or (scheme == "http" and port == 80)
            ) else f"{host}:{port}"
            headers = {
                "Host": host_hdr,
                "User-Agent": USER_AGENT,
                "Accept": "image/jpeg,image/png,image/webp,image/gif;q=0.8",
                "Connection": "close",
            }
            conn.request("GET", req_path, headers=headers)
            resp = conn.getresponse()

            if resp.status in (301, 302, 303, 307, 308):
                loc = (resp.getheader("Location") or "").strip()
                if not loc or len(loc) > MAX_URL_LENGTH:
                    return b""
                current_url = urllib.parse.urljoin(current_url, loc)
                continue

            if resp.status != 200:
                return b""

            if not _is_acceptable_content_type(resp.getheader("Content-Type")):
                return b""

            cl = resp.getheader("Content-Length")
            if cl is not None:
                try:
                    if int(cl.strip()) > max_bytes or int(cl.strip()) <= 0:
                        return b""
                except ValueError:
                    return b""

            chunks = []
            total = 0
            while True:
                if time.monotonic() > deadline:
                    return b""
                chunk = resp.read(32768)
                if not chunk:
                    break
                total += len(chunk)
                if total > max_bytes:
                    return b""
                chunks.append(chunk)
            return b"".join(chunks)
        except Exception:
            return b""
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass
    return b""


def _read_safe_local_file(real_path, max_bytes=MAX_ART_BYTES):
    """Open real_path with O_NOFOLLOW and verify regular file, owner, and size on the open fd."""
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    try:
        fd = os.open(real_path, flags)
    except OSError:
        return b""
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode):
            return b""
        if st.st_uid != os.getuid():
            return b""
        if st.st_size <= 0 or st.st_size > max_bytes:
            return b""
        chunks = []
        total = 0
        while True:
            chunk = os.read(fd, 32768)
            if not chunk:
                break
            total += len(chunk)
            if total > max_bytes:
                return b""
            chunks.append(chunk)
        return b"".join(chunks)
    except OSError:
        return b""
    finally:
        try:
            os.close(fd)
        except OSError:
            pass


def fetch_art_to_cache(url, nav_origin=None):
    """Validate and fetch url into ART_CACHE_DIR, returning a file:// URL or ''."""
    s = str(url or "").strip()
    if not s or len(s) > MAX_URL_LENGTH or CTRL_RE.search(s):
        return ""
    if nav_origin is None:
        nav_origin = get_configured_navidrome_origin()

    kind, parsed = classify_art_url(s, nav_origin=nav_origin)
    if not kind:
        return ""

    if kind == "local":
        real = _resolve_safe_local_file(parsed)
        if not real:
            return ""
        # Already a verified file in our own cache directory
        try:
            cache_real = os.path.realpath(ART_CACHE_DIR)
        except OSError:
            cache_real = ART_CACHE_DIR
        if _is_within_dir(real, cache_real) and CACHE_NAME_RE.match(os.path.basename(real)):
            data = _read_safe_local_file(real, max_bytes=MAX_ART_BYTES)
            parsed_ext, _dims = validate_image_bytes(data)
            if parsed_ext and real.endswith("." + parsed_ext):
                return "file://" + real
            return ""
        key = _cache_key("file://" + real)
        cached = _lookup_cached_file(key)
        if cached:
            return cached
        data = _read_safe_local_file(real, max_bytes=MAX_ART_BYTES)
        if not data:
            return ""
        return _store_cached_bytes(key, data)

    key = _cache_key(s)
    cached = _lookup_cached_file(key)
    if cached:
        return cached

    data = _download_bounded(s, nav_origin=nav_origin)
    if not data:
        return ""
    return _store_cached_bytes(key, data)


def fetch_art_batch(urls):
    """Resolve a bounded list of artwork URLs into local cache file:// URLs."""
    nav_origin = get_configured_navidrome_origin()
    unique = []
    seen = set()
    for raw in urls or []:
        s = str(raw or "").strip()
        if not s or s in seen:
            continue
        seen.add(s)
        unique.append(s)
        if len(unique) >= MAX_BATCH_URLS:
            break

    result = {}
    to_fetch = []
    for u in unique:
        kind, _ = classify_art_url(u, nav_origin=nav_origin)
        if not kind:
            result[u] = ""
            continue
        if kind != "local":
            hit = _lookup_cached_file(_cache_key(u))
            if hit:
                result[u] = hit
                continue
        to_fetch.append(u)

    if len(to_fetch) == 1:
        u = to_fetch[0]
        result[u] = fetch_art_to_cache(u, nav_origin=nav_origin)
    elif to_fetch:
        with concurrent.futures.ThreadPoolExecutor(max_workers=min(4, len(to_fetch))) as pool:
            futs = {pool.submit(fetch_art_to_cache, u, nav_origin): u for u in to_fetch}
            for fut, u in futs.items():
                try:
                    result[u] = fut.result() or ""
                except Exception:
                    result[u] = ""
    return result


def main():
    cmd = sys.argv[1] if len(sys.argv) >= 2 else "fetch"
    if cmd != "fetch":
        print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))
        return 1
    raw = sys.stdin.read(MAX_STDIN_BYTES + 1)
    if len(raw) > MAX_STDIN_BYTES:
        print(json.dumps({"ok": False, "error": "Input payload too large"}))
        return 1
    try:
        payload = json.loads(raw) if raw.strip() else {}
    except ValueError:
        print(json.dumps({"ok": False, "error": "Invalid JSON input"}))
        return 1
    urls = payload.get("urls") if isinstance(payload, dict) else []
    if not isinstance(urls, list):
        urls = []
    art_map = fetch_art_batch(urls)
    print(json.dumps({"ok": True, "art": art_map}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
