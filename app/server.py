#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
DARTS PUB CLUB v16 - Serveur Local Universel Python 3 (Windows / Mac / Linux)
100% Bibliotheque Standard Python (Zero installation pip requise !)
Compatible a 100% avec server.js (SSE Temps Reel + Generation QR Code SVG Hors-Ligne)
"""

import http.server
import socketserver
import socket
import json
import os
import sys
import time
import random
import threading
import queue
import urllib.parse
import webbrowser
import subprocess

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
PUBLIC_DIR = os.path.join(BASE_DIR, "public")
DEFAULT_PORT = int(os.environ.get("PORT", "3000"))

# --- 1. Detection des adresses IP locales du reseau (Box Wi-Fi / Ethernet) ---
def get_local_ips():
    candidates = []
    seen = set()

    # Methode 1 : route UDP locale (trouve l'IP principale utilisee vers la Box/routeur)
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.2)
        s.connect(("192.168.1.1", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and not ip.startswith("127.") and not ip.startswith("169.254."):
            seen.add(ip)
            candidates.append({"name": "Reseau Principal Box", "address": ip, "priority": 1})
    except Exception:
        pass

    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.2)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and ip not in seen and not ip.startswith("127.") and not ip.startswith("169.254."):
            seen.add(ip)
            candidates.append({"name": "Interface Internet Locale", "address": ip, "priority": 2})
    except Exception:
        pass

    # Methode 2 : toutes les interfaces associees au hostname
    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            ip = info[4][0]
            if ip and ip not in seen and not ip.startswith("127.") and not ip.startswith("169.254."):
                seen.add(ip)
                prio = 3 if ip.startswith("192.168.1.") else (4 if ip.startswith("192.168.") else 7)
                candidates.append({"name": f"Carte Reseau ({ip})", "address": ip, "priority": prio})
    except Exception:
        pass

    # Methode 3 : parsing rapide ifconfig / ipconfig pour lister les autres cartes eventuelles
    try:
        if sys.platform == "darwin":
            out = subprocess.check_output(["ifconfig"], text=True, stderr=subprocess.DEVNULL, timeout=1.5)
            cur_if = "Interface"
            for line in out.splitlines():
                if not line.startswith(("\t", " ")) and ":" in line:
                    cur_if = line.split(":", 1)[0]
                elif "inet " in line:
                    parts = line.strip().split()
                    if len(parts) >= 2:
                        ip = parts[1]
                        if ip not in seen and not ip.startswith("127.") and not ip.startswith("169.254."):
                            seen.add(ip)
                            prio = 2 if cur_if in ("en0", "en1") else 8
                            candidates.append({"name": cur_if, "address": ip, "priority": prio})
    except Exception:
        pass

    candidates.sort(key=lambda x: x["priority"])
    if not candidates:
        candidates.append({"name": "Localhost", "address": "127.0.0.1", "priority": 99})
    return candidates


# --- 2. Generateur QR Code SVG 100% Hors-Ligne (Reed-Solomon ECC Level L, Versions 1..6) ---
QR_VERSIONS_L = {
    1: (21, 19, 7, 1, []),
    2: (25, 34, 10, 1, [6, 18]),
    3: (29, 55, 15, 1, [6, 22]),
    4: (33, 80, 20, 1, [6, 26]),
    5: (37, 108, 26, 1, [6, 30]),
    6: (41, 136, 18, 2, [6, 34]),
}

def _make_gf():
    exp = [0] * 512
    log = [0] * 256
    x = 1
    for i in range(255):
        exp[i] = x
        exp[i + 255] = x
        log[x] = i
        x <<= 1
        if x & 0x100:
            x ^= 0x11D
    return exp, log

GF_EXP, GF_LOG = _make_gf()

def _gf_mul(x, y):
    if x == 0 or y == 0:
        return 0
    return GF_EXP[(GF_LOG[x] + GF_LOG[y]) % 255]

def _rs_encode(data, nsym):
    g = [1]
    for i in range(nsym):
        ng = [0] * (len(g) + 1)
        root = GF_EXP[i]
        for j in range(len(g)):
            ng[j] ^= g[j]
            ng[j + 1] ^= _gf_mul(g[j], root)
        g = ng
    res = list(data) + [0] * nsym
    for i in range(len(data)):
        coef = res[i]
        if coef != 0:
            for j in range(1, len(g)):
                res[i + j] ^= _gf_mul(g[j], coef)
    return res[len(data):]

def generate_qr_svg(text):
    raw = list(text.encode("utf-8"))
    ver = 1
    while ver <= 6:
        if len(raw) + 2 <= QR_VERSIONS_L[ver][1]:
            break
        ver += 1
    if ver > 6:
        raise ValueError("Texte QR trop long")
    size, cap, ecc_len, blocks, align = QR_VERSIONS_L[ver]

    bits = [0, 1, 0, 0]
    for i in range(7, -1, -1):
        bits.append((len(raw) >> i) & 1)
    for b in raw:
        for i in range(7, -1, -1):
            bits.append((b >> i) & 1)
    term = min(4, cap * 8 - len(bits))
    bits.extend([0] * term)
    while len(bits) % 8 != 0:
        bits.append(0)

    codewords = []
    for i in range(0, len(bits), 8):
        val = 0
        for j in range(8):
            val = (val << 1) | bits[i + j]
        codewords.append(val)
    pads = [0xEC, 0x11]
    pidx = 0
    while len(codewords) < cap:
        codewords.append(pads[pidx % 2])
        pidx += 1

    block_size = cap // blocks
    data_blocks, ecc_blocks = [], []
    for b in range(blocks):
        db = codewords[b * block_size:(b + 1) * block_size]
        data_blocks.append(db)
        ecc_blocks.append(_rs_encode(db, ecc_len))

    final_bytes = []
    for i in range(block_size):
        for b in range(blocks):
            final_bytes.append(data_blocks[b][i])
    for i in range(ecc_len):
        for b in range(blocks):
            final_bytes.append(ecc_blocks[b][i])

    grid = [[0] * size for _ in range(size)]
    is_func = [[False] * size for _ in range(size)]

    def set_func(r, c, val):
        if 0 <= r < size and 0 <= c < size:
            grid[r][c] = 1 if val else 0
            is_func[r][c] = True

    def draw_finder(r0, c0):
        for dr in range(-1, 8):
            for dc in range(-1, 8):
                r, c = r0 + dr, c0 + dc
                if 0 <= r < size and 0 <= c < size:
                    in_outer = (0 <= dr <= 6) and (0 <= dc <= 6)
                    border = dr in (0, 6) or dc in (0, 6)
                    center = (2 <= dr <= 4) and (2 <= dc <= 4)
                    set_func(r, c, in_outer and (border or center))

    draw_finder(0, 0)
    draw_finder(0, size - 7)
    draw_finder(size - 7, 0)

    for ar in align:
        for ac in align:
            if (ar == 6 and ac == 6) or (ar == 6 and ac == size - 7) or (ar == size - 7 and ac == 6):
                continue
            for dr in range(-2, 3):
                for dc in range(-2, 3):
                    set_func(ar + dr, ac + dc, abs(dr) == 2 or abs(dc) == 2 or (dr == 0 and dc == 0))

    for i in range(8, size - 8):
        set_func(6, i, i % 2 == 0)
        set_func(i, 6, i % 2 == 0)

    set_func(size - 8, 8, True)
    for i in range(9):
        if not is_func[8][i]:
            set_func(8, i, False)
        if not is_func[i][8]:
            set_func(i, 8, False)
    for i in range(8):
        if not is_func[8][size - 1 - i]:
            set_func(8, size - 1 - i, False)
        if not is_func[size - 1 - i][8]:
            set_func(size - 1 - i, 8, False)

    all_bits = []
    for byte in final_bytes:
        for i in range(7, -1, -1):
            all_bits.append((byte >> i) & 1)

    bit_idx = 0
    up = True
    col = size - 1
    while col > 0:
        if col == 6:
            col -= 1
        for step in range(size):
            r = (size - 1 - step) if up else step
            for dc in (0, -1):
                c = col + dc
                if not is_func[r][c]:
                    b = all_bits[bit_idx] if bit_idx < len(all_bits) else 0
                    bit_idx += 1
                    if (r + c) % 2 == 0:
                        b ^= 1
                    grid[r][c] = b
        up = not up
        col -= 2

    fmt_data = (0b01 << 3) | 0b000
    rem = fmt_data << 10
    for i in range(14, 9, -1):
        if (rem >> i) & 1:
            rem ^= 0x537 << (i - 10)
    fmt = ((fmt_data << 10) | rem) ^ 0x5412

    tl_coords = [
        (8,0),(8,1),(8,2),(8,3),(8,4),(8,5),(8,7),(8,8),
        (7,8),(5,8),(4,8),(3,8),(2,8),(1,8),(0,8)
    ]
    for i, (r, c) in enumerate(tl_coords):
        grid[r][c] = (fmt >> (14 - i)) & 1
    for i in range(7):
        grid[size - 1 - i][8] = (fmt >> (14 - i)) & 1
    for i in range(7, 15):
        grid[8][size - 15 + i] = (fmt >> (14 - i)) & 1

    margin = 3
    total = size + margin * 2
    rects = []
    for r in range(size):
        for c in range(size):
            if grid[r][c]:
                rects.append(f'<rect x="{c + margin}" y="{r + margin}" width="1" height="1" fill="#18120B"/>')
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total} {total}" shape-rendering="crispEdges">'
        f'<rect width="{total}" height="{total}" rx="2" fill="#FFFDF7"/>'
        f'{"".join(rects)}</svg>'
    )


# --- 3. Gestion des Salons Temps Reel (SSE + POST) ---
ROOMS_LOCK = threading.Lock()
ROOMS = {}
DEFAULT_ROOM_CODE = str(random.randint(1000, 9999))
ACTIVE_PORT = DEFAULT_PORT

def get_or_create_room(code):
    clean = str(code or DEFAULT_ROOM_CODE).strip()
    with ROOMS_LOCK:
        if clean not in ROOMS:
            ROOMS[clean] = {
                "code": clean,
                "state": None,
                "clients": [],
                "updatedAt": int(time.time() * 1000),
            }
        return ROOMS[clean]

def count_remotes(room):
    return sum(1 for c in room["clients"] if c["role"] == "remote")

def broadcast_to_room(room, event_type, payload, exclude_client_id=None):
    with ROOMS_LOCK:
        remotes_n = count_remotes(room)
        msg_obj = {
            "type": event_type,
            "payload": payload,
            "remotesCount": remotes_n,
            "ts": int(time.time() * 1000),
        }
        msg_str = f"data: {json.dumps(msg_obj)}\n\n"
        targets = [c for c in room["clients"] if c["clientId"] != exclude_client_id]
    for c in targets:
        c["queue"].put(msg_str)


MIME_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".js": "application/javascript; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".ico": "image/x-icon",
}


class DartsRequestHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):
        pass  # Garde le terminal propre et lisible !

    def _send_cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")

    def do_OPTIONS(self):
        self.send_response(204)
        self._send_cors()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        pathname = parsed.path
        qs = urllib.parse.parse_qs(parsed.query)

        if pathname == "/api/info":
            ips = get_local_ips()
            room_code = qs.get("room", [DEFAULT_ROOM_CODE])[0] or DEFAULT_ROOM_CODE
            selected_ip = qs.get("ip", [ips[0]["address"]])[0] or ips[0]["address"]
            remote_url = f"http://{selected_ip}:{ACTIVE_PORT}/?role=remote&room={room_code}"
            try:
                qr_svg = generate_qr_svg(remote_url)
            except Exception:
                qr_svg = ""
            room = get_or_create_room(room_code)
            with ROOMS_LOCK:
                remotes_n = count_remotes(room)

            body = json.dumps({
                "app": "darts-pub-club",
                "engine": "python3",
                "port": ACTIVE_PORT,
                "defaultRoom": DEFAULT_ROOM_CODE,
                "room": room_code,
                "ips": ips,
                "selectedIp": selected_ip,
                "hostname": socket.gethostname(),
                "remoteUrl": remote_url,
                "qrSvg": qr_svg,
                "remotesCount": remotes_n,
            }).encode("utf-8")
            self.send_response(200)
            self._send_cors()
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return

        if pathname == "/api/events":
            room_code = qs.get("room", [DEFAULT_ROOM_CODE])[0] or DEFAULT_ROOM_CODE
            role = qs.get("role", ["host"])[0] or "host"
            client_id = qs.get("clientId", [str(random.random())])[0]
            room = get_or_create_room(room_code)

            self.send_response(200)
            self._send_cors()
            self.send_header("Content-Type", "text/event-stream; charset=utf-8")
            self.send_header("Cache-Control", "no-cache, no-transform")
            self.send_header("Connection", "keep-alive")
            self.send_header("X-Accel-Buffering", "no")
            self.end_headers()

            q = queue.Queue()
            client_obj = {"queue": q, "role": role, "clientId": client_id}
            with ROOMS_LOCK:
                room["clients"].append(client_obj)
                init_msg = json.dumps({
                    "type": "INIT",
                    "payload": room["state"],
                    "room": room_code,
                    "remotesCount": count_remotes(room),
                })

            try:
                self.wfile.write(f"data: {init_msg}\n\n".encode("utf-8"))
                self.wfile.flush()
                broadcast_to_room(room, "PRESENCE", {"role": role, "event": "joined"}, exclude_client_id=client_id)

                while True:
                    try:
                        chunk = q.get(timeout=20.0)
                        self.wfile.write(chunk.encode("utf-8"))
                        self.wfile.flush()
                    except queue.Empty:
                        self.wfile.write(b": ping\n\n")
                        self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError, OSError):
                pass
            finally:
                with ROOMS_LOCK:
                    if client_obj in room["clients"]:
                        room["clients"].remove(client_obj)
                broadcast_to_room(room, "PRESENCE", {"role": role, "event": "left"})
            return

        # Fichiers statiques dans public/
        rel = "index.html" if pathname in ("/", "") else pathname.lstrip("/")
        safe_path = os.path.normpath(os.path.join(PUBLIC_DIR, rel))
        if not safe_path.startswith(PUBLIC_DIR) or not os.path.isfile(safe_path):
            safe_path = os.path.join(PUBLIC_DIR, "index.html")

        try:
            with open(safe_path, "rb") as f:
                content = f.read()
            ext = os.path.splitext(safe_path)[1].lower()
            ctype = MIME_TYPES.get(ext, "application/octet-stream")
            self.send_response(200)
            self._send_cors()
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)
        except Exception:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path != "/api/message":
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))
            raw_body = self.rfile.read(min(length, 10 * 1024 * 1024)).decode("utf-8")
            data = json.loads(raw_body or "{}")
            room_code = data.get("room") or DEFAULT_ROOM_CODE
            room = get_or_create_room(room_code)
            msg_type = data.get("type")
            client_id = data.get("clientId")
            payload = data.get("payload")

            if msg_type == "STATE_SYNC":
                with ROOMS_LOCK:
                    room["state"] = payload
                    room["updatedAt"] = int(time.time() * 1000)
                broadcast_to_room(room, "STATE_SYNC", payload, exclude_client_id=client_id)
            elif msg_type == "REMOTE_ACTION":
                broadcast_to_room(room, "REMOTE_ACTION", payload, exclude_client_id=client_id)

            with ROOMS_LOCK:
                rem_n = count_remotes(room)
            resp = json.dumps({"ok": True, "remotesCount": rem_n}).encode("utf-8")
            self.send_response(200)
            self._send_cors()
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(resp)))
            self.end_headers()
            self.wfile.write(resp)
        except Exception as e:
            err = json.dumps({"ok": False, "error": str(e)}).encode("utf-8")
            self.send_response(400)
            self._send_cors()
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(err)))
            self.end_headers()
            self.wfile.write(err)


class ThreadingDartsServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def check_already_running(port):
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/info", timeout=0.6) as resp:
            if resp.status == 200:
                info = json.loads(resp.read().decode("utf-8"))
                if "defaultRoom" in info and "qrSvg" in info:
                    return info
    except Exception:
        pass
    return None


def main():
    global ACTIVE_PORT

    # Si le serveur Darts Pub Club tourne DEJA en arriere-plan, on rouvre simplement l'onglet !
    existing = check_already_running(DEFAULT_PORT)
    if existing:
        url = f"http://localhost:{DEFAULT_PORT}/?role=host&room={existing.get('defaultRoom', '')}"
        print(f"🎯 Darts Pub Club est deja actif ! Reouverture de {url} ...")
        if not os.environ.get("NO_OPEN"):
            webbrowser.open(url)
        return

    httpd = None
    for candidate_port in range(DEFAULT_PORT, DEFAULT_PORT + 11):
        try:
            httpd = ThreadingDartsServer(("0.0.0.0", candidate_port), DartsRequestHandler)
            ACTIVE_PORT = candidate_port
            break
        except OSError:
            continue

    if httpd is None:
        print("❌ Impossible d'ouvrir un port local entre 3000 et 3010.")
        sys.exit(1)

    ips = get_local_ips()
    main_ip = ips[0]["address"]
    host_url = f"http://localhost:{ACTIVE_PORT}/?role=host&room={DEFAULT_ROOM_CODE}"
    iphone_url = f"http://{main_ip}:{ACTIVE_PORT}/?role=remote&room={DEFAULT_ROOM_CODE}"

    print("\n============================================================")
    print("   🎯 DARTS PUB CLUB v16 - SERVEUR WI-FI ACTIF (PYTHON 3)")
    print("============================================================")
    print(f" 🖥️  Grand Ecran Ordinateur     : {host_url}")
    print(f" 📱 Telecommande iPhone/Mobile : {iphone_url}")
    print(f" 🔑 Code Salon actif           : {DEFAULT_ROOM_CODE}")
    print("------------------------------------------------------------")
    print(" 💡 Scanne le QR Code a l'ecran avec ton telephone en Wi-Fi.")
    print("    (Garde cette fenetre ouverte pendant la partie)")
    print("============================================================\n")

    if not os.environ.get("NO_OPEN"):
        threading.Timer(0.4, lambda: webbrowser.open(host_url)).start()

    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\n👋 Fermeture du serveur Darts Pub Club. A bientot !")
        httpd.server_close()


if __name__ == "__main__":
    main()
