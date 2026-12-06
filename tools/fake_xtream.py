#!/usr/bin/env python3
"""Local fake Xtream Codes server for the CI screenshots and manual tests.

Everything here is invented: channel, film and series names, categories, posters (generated
gradients) and the account. Video comes from the test clips in Tests/Media, so nothing leaves
the machine. Login: user "demo", password "demo".

    python3 tools/fake_xtream.py [port]         (default 8099)
    BIG=1 python3 tools/fake_xtream.py          (adds ~70 000 films to test a big catalogue)

Test helpers (v1.3, same as the Android fake server of v1.6):
- Programme guide: channels whose id isn't a multiple of 4 have an epg_channel_id; get_short_epg and
  get_simple_data_table give 30-min programmes around now (titles / descriptions in base64, as real panels do).
- youtube_trailer in get_vod_info (even film ids) and get_series_info (even series ids).
- Film 5037 « Test langues (FR/EN) » is an mp4 with two audio languages (Tests/Media/lang.mp4).
- Film 5038 « Horizon Lointain (6 min) » (v1.5) is an HLS stream of 6 minutes (the 6 s clip repeated, like an
  episode), long enough to pause, seek and go full screen in the inline-player UI test.
- Films and episodes in mp4 are served padded to PAD_MB (default 12) with an mp4 « free » box, so a
  download lasts long enough to measure its speed, pause it and resume it (Range).
- GET /__bump?series=ID       -> that series' last_modified becomes now (new-episode badge test).
- GET /__mode?one=1&code=403  -> one connection at a time: a video request while another video transfer (other
                                 path) is still running is refused with that HTTP code. one=0 turns it off.
- GET /__mode?down=1          -> every video request (live, film, episode, HLS) answers 503: a cut, to test the
                                 automatic reconnection. down=0 brings the streams back.
- GET /__stats                -> requests counted per action / kind, transfers running, finished transfers with
                                 their real speed (bytes sent / seconds), to check the app's speed limit.
- HEAD on a video path gives its size without the body.

v1.4 (remote activation, local relay tools/relay/local.mjs on RELAY_URL, default http://127.0.0.1:8787): the UI test
reads the code shown by the app, then asks this server to drop a profile in that code's box with the reference
script tools/relay/send.mjs (an XCUITest can't run node itself):
- GET /__relay?code=K7P29XQM&kind=ok&name=Maison  -> send.mjs <relay> <code> http://127.0.0.1:PORT demo demo <name>
  kind=bad    -> the same with a wrong password (« faux »): the app must fill in the form and show the error;
  kind=m3u    -> send.mjs <relay> <code> --m3u <this server's get.php> <name>;
  kind=other  -> a body sealed for another code (00000000) put in this code's box (--raw): unreadable (HMAC);
  kind=delete -> empties this code's box (DELETE, as the app does).
  Answer: {"rc": exit code, "out": what send.mjs printed, "box": box id}.
"""
import base64
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import urllib.request
import threading
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "Tests", "Media")
USER, PASS = "demo", "demo"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8099
NOW = int(time.time())
PAD = int(float(os.environ.get("PAD_MB", "12")) * 1_000_000)
TRAILER = "aqz-KE-bpKQ"
LONG_FILM = "5038"
RELAY = os.environ.get("RELAY_URL", "http://127.0.0.1:8787").rstrip("/")
SEND = os.path.join(ROOT, "tools", "relay", "send.mjs")

# ---------------------------------------------------------------- invented catalogue

LIVE_CATS = [
    ("1", "Infos"), ("2", "Sport"), ("3", "Cinéma"), ("4", "Jeunesse"),
    ("5", "Musique"), ("6", "Documentaires"), ("7", "قنوات عربية"), ("8", "Adultes +18 (test)"),
]
LIVE_NAMES = {
    "1": ["Lagon Info", "Encre Actu 24", "Horizon Monde", "Info Express Démo", "Le Fil Continu", "Région Plus"],
    "2": ["Sport Lagon 1", "Sport Lagon 2", "Arena Démo", "Stade Direct", "Vélo & Montagne", "Glisse TV"],
    "3": ["Ciné Classique", "Ciné Frisson", "Ciné Famille", "Grand Écran Démo", "Séance Nocturne"],
    "4": ["Petits Explorateurs", "Dessins Animés Démo", "Ludo Junior", "Contes du Soir"],
    "5": ["Rythmes FM Vision", "Jazz Lagon", "Hits Démo", "Classique Live"],
    "6": ["Planète Curieuse", "Océans Démo", "Histoire Vivante", "Sciences & Ciel"],
    "7": ["قناة الأفق", "الأخبار التجريبية", "رياضة لاغون", "أطفال المرح", "دراما الشرق", "وثائقي العالم"],
    "8": ["Canal Minuit (test)", "Nuit Privée (test)"],
}
VOD_CATS = [("10", "Action"), ("11", "Comédie"), ("12", "Drame"), ("13", "Animation"),
            ("14", "Science-fiction"), ("15", "أفلام عربية")]
VOD_NAMES = {
    "10": ["Le Dernier Convoi", "Opération Lagon", "Course contre la nuit", "Zone Rouge", "L'Évadé du port",
           "Mission Encre", "Tempête sur la ville", "Le Garde du phare"],
    "11": ["Mon voisin le chef", "Trois mariages et un chat", "Vacances en panne", "Le Grand Bazar",
           "Pas de souci, Simone", "La Colocation", "Le Roi du karaoké"],
    "12": ["Les Saisons du verger", "Lettre à ma sœur", "Le Silence des vagues", "Après la pluie",
           "Le Pianiste de la gare", "Un été à Tanger"],
    "13": ["Pipo le robot", "La Forêt des lucioles", "Capitaine Bulle", "Le Royaume de sucre", "Nuage et Plume"],
    "14": ["Orbite 9", "Les Jardins de Mars", "Signal perdu", "Chronos 2085", "La Dernière Station"],
    "15": ["رحلة إلى الصحراء", "بيت الجدة", "ليلة في القاهرة", "حكاية البحر", "الطريق الطويل"],
}
SER_CATS = [("20", "Séries policières"), ("21", "Séries comiques"), ("22", "Séries jeunesse"), ("23", "مسلسلات عربية")]
SER_NAMES = {
    "20": ["Brigade du Lagon", "Les Enquêtes d'Inès", "Quai 17", "Nuit Blanche à Lyon"],
    "21": ["La Famille Martin", "Bureau 404", "Les Voisins d'en face"],
    "22": ["Les Aventuriers du grenier", "Mila et les étoiles", "Robo-Club"],
    "23": ["أيام الحي", "عائلة النور", "أسرار المدينة"],
}

PLOTS = [
    "Une histoire inventée pour la démonstration de Player TV : personnages, lieux et intrigue sont fictifs.",
    "Récit fictif de démonstration. Aucune œuvre réelle n'est représentée.",
    "قصة خيالية للعرض التوضيحي فقط.",
]


def host(handler):
    return handler.headers.get("Host") or f"127.0.0.1:{PORT}"


def build():
    live, vod, series = [], [], []
    sid = 1000
    for cid, _ in LIVE_CATS:
        for name in LIVE_NAMES[cid]:
            sid += 1
            live.append({"num": len(live) + 1, "name": name, "stream_type": "live", "stream_id": sid,
                         "stream_icon": f"/img/logo/{sid}.png",
                         "epg_channel_id": f"ch{sid}.demo" if sid % 4 else None,
                         "added": str(NOW - sid * 3600), "category_id": cid, "tv_archive": 0})
    vid = 5000
    for cid, _ in VOD_CATS:
        for i, name in enumerate(VOD_NAMES[cid]):
            vid += 1
            vod.append({"num": len(vod) + 1, "name": name, "stream_type": "movie", "stream_id": vid,
                        "stream_icon": f"/img/poster/{vid}.png", "rating": "7.2",
                        "added": str(NOW - (vid % 97) * 86400), "category_id": cid,
                        "container_extension": "mkv" if i % 3 == 2 else "mp4"})
    vid += 1   # 5037: two audio languages (download export test)
    vod.append({"num": len(vod) + 1, "name": "Test langues (FR/EN)", "stream_type": "movie", "stream_id": vid,
                "stream_icon": f"/img/poster/{vid}.png", "rating": "7.0", "added": str(NOW - 40 * 86400),
                "category_id": "12", "container_extension": "mp4"})
    vid += 1   # 5038: 6 min HLS film (v1.5, inline player test)
    vod.append({"num": len(vod) + 1, "name": "Horizon Lointain (6 min)", "stream_type": "movie", "stream_id": vid,
                "stream_icon": f"/img/poster/{vid}.png", "rating": "7.4", "added": str(NOW - 41 * 86400),
                "category_id": "14", "container_extension": "m3u8"})
    if os.environ.get("BIG") == "1":
        for n in range(70000):
            vid += 1
            cid = VOD_CATS[n % len(VOD_CATS)][0]
            vod.append({"num": len(vod) + 1, "name": f"Film de test {n + 1:05d}", "stream_type": "movie",
                        "stream_id": vid, "stream_icon": "", "added": str(NOW - n), "category_id": cid,
                        "container_extension": "mp4"})
    rid = 8000
    for cid, _ in SER_CATS:
        for name in SER_NAMES[cid]:
            rid += 1
            series.append({"num": len(series) + 1, "name": name, "series_id": rid,
                           "cover": f"/img/poster/{rid}.png", "plot": PLOTS[rid % len(PLOTS)],
                           "last_modified": str(NOW - (rid % 50) * 86400), "category_id": cid})
    return live, vod, series


LIVE, VOD, SERIES = build()


def series_info(handler, rid):
    sr = next((s for s in SERIES if str(s["series_id"]) == str(rid)), None)
    if sr is None:
        return {"seasons": [], "info": {}, "episodes": {}}
    eps = {}
    for season in (1, 2):
        lst = []
        for n in range(1, 7):
            eid = int(rid) * 100 + season * 10 + n
            ext = "m3u8" if (season, n) == (1, 1) else ("mkv" if n == 3 else "mp4")
            lst.append({"id": str(eid), "episode_num": n, "title": f"Épisode {n}",
                        "container_extension": ext, "season": season,
                        "info": {"movie_image": f"http://{host(handler)}/img/still/{eid}.png", "duration_secs": 6}})
        eps[str(season)] = lst
    return {"seasons": [{"season_number": 1}, {"season_number": 2}],
            "info": {"name": sr["name"], "plot": sr["plot"], "cover": sr["cover"],
                     "youtube_trailer": TRAILER if int(rid) % 2 == 0 else ""}, "episodes": eps}


SHOWS = ["Le journal", "Météo", "Documentaire : les océans", "Film : La grande aventure", "Sport en direct",
         "Magazine auto", "Dessins animés", "Débat du soir", "Série : Les voisins", "Concert", "الأخبار", "Cuisine facile"]


def b64(text):
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def epg(stream_id, limit):
    try:
        sid = int(stream_id)
    except ValueError:
        return {"epg_listings": []}
    if sid % 4 == 0:
        return {"epg_listings": []}
    slot = 1800
    start = int(time.time()) // slot * slot
    out = []
    for k in range(limit):
        a, b = start + k * slot, start + (k + 1) * slot
        title = SHOWS[(sid + a // slot) % len(SHOWS)]
        out.append({"id": str(a), "epg_id": str(sid), "title": b64(title), "lang": "fr",
                    "start": time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(a)),
                    "end": time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(b)),
                    "description": b64(f"{title} — émission de test sur la chaîne {sid}."),
                    "channel_id": f"ch{sid}.demo", "start_timestamp": str(a), "stop_timestamp": str(b)})
    return {"epg_listings": out}


STATS = {}
ACTIVE = {}             # transfer id -> path (video transfers being sent)
DONE = []               # finished video transfers: path, bytes, seconds, MB/s
MODE = {"one": False, "code": 403, "down": False}
LOCK = threading.Lock()


def count(key):
    with LOCK:
        STATS[key] = STATS.get(key, 0) + 1


def absolute(handler, rows, key):
    out = []
    for r in rows:
        r = dict(r)
        if r.get(key, "").startswith("/"):
            r[key] = f"http://{host(handler)}{r[key]}"
        out.append(r)
    return out

# ---------------------------------------------------------------- generated pictures (PNG, no library)

PALETTE = [(0x1F, 0xC8, 0xA9), (0x0B, 0x10, 0x20), (0x3B, 0x5B, 0xDB), (0xE0, 0x8E, 0x2B),
           (0xC2, 0x3B, 0x6E), (0x2E, 0x8B, 0x57), (0x6A, 0x4C, 0xC9), (0x1C, 0x7E, 0xA8)]
_png_cache = {}
_png_lock = threading.Lock()


def png(w, h, seed):
    key = (w, h, seed)
    with _png_lock:
        if key in _png_cache:
            return _png_cache[key]
    a = PALETTE[seed % len(PALETTE)]
    b = PALETTE[(seed // 3 + 1) % len(PALETTE)]
    rows = bytearray()
    for y in range(h):
        t = y / max(h - 1, 1)
        rows.append(0)
        for x in range(w):
            # Diagonal gradient with a soft circle: reads as artwork at thumbnail size.
            u = (t + x / max(w - 1, 1)) / 2
            cx, cy = x - w * 0.68, y - h * 0.32
            ring = 0.18 if (cx * cx + cy * cy) < (min(w, h) * 0.22) ** 2 else 0.0
            for c in range(3):
                v = a[c] * (1 - u) + b[c] * u
                v = v + (255 - v) * ring
                rows.append(int(v))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))
    with _png_lock:
        _png_cache[key] = data
    return data

# ---------------------------------------------------------------- HTTP

MEDIA_FILES = {"ts": ("sample.ts", "video/mp2t"), "mkv": ("sample.mkv", "video/x-matroska"),
               "mp4": ("sample.mp4", "video/mp4"), "lang": ("lang.mp4", "video/mp4")}
_media_cache = {}


def media_bytes(key, pad):
    """The test clip; an mp4 film or episode is padded with a « free » box (still a valid mp4)."""
    with _png_lock:
        if (key, pad) in _media_cache:
            return _media_cache[(key, pad)]
    name, _ = MEDIA_FILES[key]
    with open(os.path.join(MEDIA, name), "rb") as f:
        data = f.read()
    if pad and name.endswith(".mp4") and len(data) + 8 < PAD:
        size = PAD - len(data)
        data = data + struct.pack(">I", size) + b"free" + bytes(size - 8)
    with _png_lock:
        _media_cache[(key, pad)] = data
    return data


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("fake-xtream %s\n" % (fmt % args))

    def send_bytes(self, body, ctype, status=200, extra=None):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def send_json(self, obj):
        self.send_bytes(json.dumps(obj, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        url = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(url.query).items()}
        path = url.path
        if path == "/__bump":
            rid = q.get("series", "0")
            with LOCK:
                for s in SERIES:
                    if str(s["series_id"]) == rid:
                        s["last_modified"] = str(int(time.time()))
            print("BUMP series", rid, flush=True)
            return self.send_json({"bumped": rid})
        if path == "/__mode":
            if "one" in q or "code" in q:
                MODE["one"] = q.get("one", "0") == "1"
                MODE["code"] = int(q.get("code", "403"))
            if "down" in q:
                MODE["down"] = q.get("down", "0") == "1"
            print("MODE", MODE, flush=True)
            return self.send_json(MODE)
        if path == "/__relay":
            return self.send_json(relay_helper(q))
        if path == "/__stats":
            with LOCK:
                return self.send_json({"stats": STATS, "active": list(ACTIVE.values()), "done": DONE[-50:]})
        if path == "/player_api.php":
            return self.api(q)
        if path == "/get.php":
            return self.playlist(q)
        m = re.fullmatch(r"/img/(logo|poster|still)/(\d+)\.png", path)
        if m:
            kind, n = m.group(1), int(m.group(2))
            size = {"logo": (96, 64), "poster": (160, 240), "still": (192, 108)}[kind]
            return self.send_bytes(png(size[0], size[1], n), "image/png", extra={"Cache-Control": "max-age=86400"})
        m = re.fullmatch(r"/(live|movie|series)/([^/]+)/([^/]+)/(\d+)\.(\w+)", path)
        if m:
            if (m.group(2), m.group(3)) != (USER, PASS):
                return self.send_bytes(b"forbidden", "text/plain", 403)
            if MODE["down"]:
                print("COUPÉ (down=1) :", path, flush=True)
                return self.send_bytes(b"service unavailable", "text/plain", 503)
            ext = m.group(5).lower()
            if ext == "m3u8":
                return self.hls(m.group(1), m.group(4))
            kind = m.group(1)
            key = "lang" if (kind == "movie" and m.group(4) == "5037") else ext
            return self.media(key, pad=kind in ("movie", "series"))
        if path.startswith("/hls/segment.ts") and MODE["down"]:
            return self.send_bytes(b"service unavailable", "text/plain", 503)
        if path.startswith("/hls/segment.ts"):
            return self.media("ts", pad=False, track=False)
        self.send_bytes(b"not found", "text/plain", 404)

    def api(self, q):
        if (q.get("username"), q.get("password")) != (USER, PASS):
            return self.send_json({"user_info": {"auth": 0}})
        action = q.get("action", "")
        count(action or "login")
        if action == "":
            h = host(self)
            return self.send_json({
                "user_info": {"username": USER, "auth": 1, "status": "Active", "exp_date": str(NOW + 180 * 86400),
                              "is_trial": "0", "active_cons": "0", "created_at": str(NOW - 86400),
                              "max_connections": "1", "allowed_output_formats": ["m3u8", "ts"]},
                "server_info": {"url": h.split(":")[0], "port": h.split(":")[-1], "server_protocol": "http",
                                "timezone": "Europe/Paris", "timestamp_now": NOW}})
        if action == "get_live_categories":
            return self.send_json([{"category_id": c, "category_name": n, "parent_id": 0} for c, n in LIVE_CATS])
        if action == "get_vod_categories":
            return self.send_json([{"category_id": c, "category_name": n, "parent_id": 0} for c, n in VOD_CATS])
        if action == "get_series_categories":
            return self.send_json([{"category_id": c, "category_name": n, "parent_id": 0} for c, n in SER_CATS])
        if action == "get_live_streams":
            return self.send_json(absolute(self, LIVE, "stream_icon"))
        if action == "get_vod_streams":
            return self.send_json(absolute(self, VOD, "stream_icon"))
        if action == "get_series":
            return self.send_json(absolute(self, SERIES, "cover"))
        if action == "get_series_info":
            return self.send_json(series_info(self, q.get("series_id", "")))
        if action == "get_vod_info":
            vid = q.get("vod_id", "0")
            mv = next((v for v in VOD if str(v["stream_id"]) == vid), None)
            even = vid.isdigit() and int(vid) % 2 == 0
            return self.send_json({"info": {"plot": PLOTS[int(vid) % len(PLOTS)] if mv else "", "duration_secs": 6,
                                            "youtube_trailer": TRAILER if mv and even else ""},
                                   "movie_data": {"stream_id": vid, "name": mv["name"] if mv else ""}})
        if action in ("get_short_epg", "get_simple_data_table"):
            lim = int(q.get("limit", "4") or 4) if action == "get_short_epg" else 48
            return self.send_json(epg(q.get("stream_id", "0"), lim))
        self.send_json([])

    def playlist(self, q):
        if (q.get("username"), q.get("password")) != (USER, PASS):
            return self.send_bytes(b"", "audio/x-mpegurl", 403)
        h = host(self)
        lines = ["#EXTM3U"]
        names = dict(LIVE_CATS)
        for s in LIVE:
            lines.append(f'#EXTINF:-1 tvg-id="" tvg-logo="http://{h}{s["stream_icon"]}" group-title="{names[s["category_id"]]}",{s["name"]}')
            lines.append(f"http://{h}/live/{USER}/{PASS}/{s['stream_id']}.ts")
        self.send_bytes(("\n".join(lines) + "\n").encode("utf-8"), "audio/x-mpegurl")

    def hls(self, kind, sid=""):
        # The 6 s test clip repeated: 3 minutes for a channel, 6 for an episode and film 5038, once for a film.
        repeat = 60 if (kind, sid) == ("movie", LONG_FILM) else {"live": 30, "series": 60}.get(kind, 1)
        lines = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:7", "#EXT-X-MEDIA-SEQUENCE:0",
                 "#EXT-X-PLAYLIST-TYPE:VOD"]
        for i in range(repeat):
            if i:
                lines.append("#EXT-X-DISCONTINUITY")
            lines += ["#EXTINF:6.000,", f"/hls/segment.ts?n={i}"]
        lines.append("#EXT-X-ENDLIST")
        self.send_bytes(("\n".join(lines) + "\n").encode(), "application/vnd.apple.mpegurl")

    def media(self, key, pad, track=True):
        name, ctype = MEDIA_FILES.get(key, MEDIA_FILES["mp4"])
        data = media_bytes(key if key in MEDIA_FILES else "mp4", pad)
        # ETag / Last-Modified: iOS needs them to resume a background download (resume data).
        status, start, end = 200, 0, len(data) - 1
        extra = {"Accept-Ranges": "bytes", "ETag": f'"{key}-{len(data)}"',
                 "Last-Modified": time.strftime("%a, %d %b %Y %H:%M:%S GMT", time.gmtime(NOW - 86400))}
        rng = self.headers.get("Range")
        if rng:
            m = re.fullmatch(r"bytes=(\d*)-(\d*)", rng.strip())
            if m:
                start = int(m.group(1)) if m.group(1) else max(len(data) - int(m.group(2) or 0), 0)
                end = int(m.group(2)) if m.group(1) and m.group(2) else len(data) - 1
                end = min(end, len(data) - 1)
                if start > end:
                    return self.send_bytes(b"", ctype, 416, {"Content-Range": f"bytes */{len(data)}"})
                status = 206
                extra["Content-Range"] = f"bytes {start}-{end}/{len(data)}"
        if self.command == "HEAD" or not track:
            return self.send_bytes(data[start:end + 1], ctype, status, extra)
        path = urlparse(self.path).path
        count(path.split("/")[1])
        with LOCK:
            busy = MODE["one"] and any(v != path for v in ACTIVE.values())
        if busy:
            print("REFUSÉ (une seule connexion) :", path, flush=True)
            return self.send_bytes(b'{"error":"max connections reached"}', "application/json", MODE["code"])
        tid = object()
        with LOCK:
            ACTIVE[tid] = path
        t0, sent = time.time(), 0
        try:
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(end - start + 1))
            for k, v in extra.items():
                self.send_header(k, v)
            self.end_headers()
            pos = start
            while pos <= end:
                chunk = data[pos:min(pos + 65536, end + 1)]
                self.wfile.write(chunk)
                sent += len(chunk)
                pos += len(chunk)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass
        finally:
            secs = max(time.time() - t0, 0.001)
            with LOCK:
                ACTIVE.pop(tid, None)
                if sent > 1_000_000:
                    DONE.append({"path": path, "range": rng or "", "bytes": sent, "seconds": round(secs, 2),
                                 "MBps": round(sent / secs / 1_000_000, 2)})
            if sent > 1_000_000:
                print(f"TRANSFERT {path} {rng or ''} : {sent} octets en {secs:.1f} s = {sent / secs / 1_000_000:.2f} Mo/s",
                      flush=True)

def box_id(code):
    """Box id of a device code (SPEC-RELAY: PBKDF2-HMAC-SHA256, 100 000 iterations, bytes 0 to 31)."""
    k = hashlib.pbkdf2_hmac("sha256", code.encode(), b"playertv-relay-v1", 100000, 96)
    return k[:32].hex()


def relay_helper(q):
    code, kind, name = q.get("code", "").replace("-", "").upper(), q.get("kind", "ok"), q.get("name", "Maison")
    me = f"http://127.0.0.1:{PORT}"

    def send(*args):
        r = subprocess.run(["node", SEND, RELAY, *args], capture_output=True, text=True, encoding="utf-8", timeout=60)
        return r.returncode, (r.stdout + r.stderr).strip()

    if kind == "delete":
        req = urllib.request.Request(f"{RELAY}/v1/box/{box_id(code)}", method="DELETE")
        with urllib.request.urlopen(req, timeout=10) as r:
            rc, out = 0, f"DELETE -> {r.status}"
    elif kind == "bad":
        rc, out = send(code, me, USER, "faux", name)
    elif kind == "m3u":
        rc, out = send(code, "--m3u", f"{me}/get.php?username={USER}&password={PASS}&type=m3u_plus", name)
    elif kind == "other":
        rc, out = send("00000000", me, USER, PASS, name)
        body = out.split()[-1]   # send.mjs ends with « corps scellé (pour --raw) : <body> »
        urllib.request.urlopen(urllib.request.Request(f"{RELAY}/v1/box/{box_id('00000000')}", method="DELETE"), timeout=10)
        rc, out2 = send(code, "--raw", body)
        out += " | " + out2
    else:
        rc, out = send(code, me, USER, PASS, name)
    print(f"RELAIS {kind} {code}: rc={rc} {out.splitlines()[0] if out else ''}", flush=True)
    return {"rc": rc, "out": out, "box": box_id(code) if code else ""}


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print(f"fake-xtream on 127.0.0.1:{PORT}: {len(LIVE)} live, {len(VOD)} films, {len(SERIES)} series", flush=True)
    srv.serve_forever()
