"""NeuroLink web server + Connect relay.

Serves the Flutter web build and a tiny message relay so people using
different modes (Vocal, EyeUnlock, Deaf) can talk to each other from
different laptops by opening the same link.

Standard library only: run it with any Python 3.9+.

    python server/neurolink_server.py                 # http://0.0.0.0:8765
    python server/neurolink_server.py --port 9000
    python server/neurolink_server.py --web build/web --host 127.0.0.1

API (all JSON):
    GET  /api/info                         -> {"lanUrls": [...]}
    POST /api/rooms                        -> {"code": "4821"}
    POST /api/rooms/<code>/join            {name, mode}       -> {memberId, room}
    POST /api/rooms/<code>/send            {memberId, text}   -> {message}
    POST /api/rooms/<code>/leave           {memberId}         -> {}
    GET  /api/rooms/<code>/poll?member=ID&after=N   (long poll, up to ~20 s)
                                           -> {messages, members, lastId}
"""

from __future__ import annotations

import argparse
import json
import mimetypes
import os
import random
import socket
import sys
import threading
import time
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

POLL_WAIT_S = 20.0
MEMBER_OFFLINE_S = 45.0  # not polled for this long -> shown offline
MEMBER_DROP_S = 120.0  # not polled for this long -> removed ("left")
ROOM_IDLE_S = 12 * 3600.0
MAX_TEXT = 1000
MAX_NAME = 40
MAX_MESSAGES = 500
MODES = {"vocal", "eye", "deaf"}

mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("text/javascript", ".mjs")
mimetypes.add_type("text/javascript", ".js")
mimetypes.add_type("application/json", ".json")


class Room:
    def __init__(self, code: str):
        self.code = code
        self.members: dict[str, dict] = {}
        self.messages: list[dict] = []
        self.next_id = 1
        self.touched = time.time()

    def add_message(self, member: dict | None, text: str, system: bool = False) -> dict:
        msg = {
            "id": self.next_id,
            "memberId": member["id"] if member else "",
            "name": member["name"] if member else "",
            "mode": member["mode"] if member else "",
            "text": text,
            "system": system,
            "ts": int(time.time() * 1000),
        }
        self.next_id += 1
        self.messages.append(msg)
        if len(self.messages) > MAX_MESSAGES:
            del self.messages[: len(self.messages) - MAX_MESSAGES]
        self.touched = time.time()
        return msg

    def member_list(self) -> list[dict]:
        now = time.time()
        return [
            {
                "id": m["id"],
                "name": m["name"],
                "mode": m["mode"],
                "online": now - m["seen"] < MEMBER_OFFLINE_S,
            }
            for m in self.members.values()
        ]


class Relay:
    def __init__(self):
        self.rooms: dict[str, Room] = {}
        self.cond = threading.Condition()

    def create_room(self) -> str:
        with self.cond:
            self._sweep()
            for _ in range(200):
                code = f"{random.randint(1000, 9999)}"
                if code not in self.rooms:
                    self.rooms[code] = Room(code)
                    return code
            raise RuntimeError("no free room codes")

    def join(self, code: str, name: str, mode: str) -> tuple[dict, dict]:
        with self.cond:
            self._sweep()
            room = self.rooms.get(code)
            if room is None:
                raise KeyError(code)
            member = {
                "id": f"m{random.getrandbits(48):012x}",
                "name": name,
                "mode": mode,
                "seen": time.time(),
            }
            room.members[member["id"]] = member
            room.add_message(None, f"{name} joined ({_mode_label(mode)})", system=True)
            self.cond.notify_all()
            return member, self._snapshot(room, 0)

    def send(self, code: str, member_id: str, text: str) -> dict:
        with self.cond:
            room = self.rooms.get(code)
            if room is None:
                raise KeyError(code)
            member = room.members.get(member_id)
            if member is None:
                raise PermissionError(member_id)
            member["seen"] = time.time()
            msg = room.add_message(member, text)
            self.cond.notify_all()
            return msg

    def leave(self, code: str, member_id: str) -> None:
        with self.cond:
            room = self.rooms.get(code)
            if room is None:
                return
            member = room.members.pop(member_id, None)
            if member is not None:
                room.add_message(None, f"{member['name']} left", system=True)
                self.cond.notify_all()

    def poll(self, code: str, member_id: str, after: int) -> dict:
        deadline = time.time() + POLL_WAIT_S
        with self.cond:
            while True:
                room = self.rooms.get(code)
                if room is None:
                    raise KeyError(code)
                member = room.members.get(member_id)
                if member is None:
                    raise PermissionError(member_id)
                member["seen"] = time.time()
                room.touched = time.time()
                if room.next_id - 1 > after:
                    return self._snapshot(room, after)
                left = deadline - time.time()
                if left <= 0:
                    return self._snapshot(room, after)
                self.cond.wait(timeout=min(left, 5.0))
                self._sweep()

    def _snapshot(self, room: Room, after: int) -> dict:
        return {
            "code": room.code,
            "messages": [m for m in room.messages if m["id"] > after],
            "members": room.member_list(),
            "lastId": room.next_id - 1,
        }

    def _sweep(self) -> None:
        """Drops members that stopped polling and rooms nobody uses."""
        now = time.time()
        changed = False
        for code in list(self.rooms):
            room = self.rooms[code]
            for mid in list(room.members):
                m = room.members[mid]
                if now - m["seen"] > MEMBER_DROP_S:
                    del room.members[mid]
                    room.add_message(None, f"{m['name']} left", system=True)
                    changed = True
            if now - room.touched > ROOM_IDLE_S:
                del self.rooms[code]
        if changed:
            self.cond.notify_all()


def _mode_label(mode: str) -> str:
    return {"vocal": "Vocal mode", "eye": "EyeUnlock mode", "deaf": "Deaf mode"}.get(
        mode, mode
    )


def lan_urls(port: int) -> list[str]:
    ips: set[str] = set()
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("10.255.255.255", 1))  # no packet is sent
        ips.add(s.getsockname()[0])
        s.close()
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ips.add(info[4][0])
    except OSError:
        pass
    # 127.x is this machine only; 169.254.x is an unconfigured adapter.
    ips = {ip for ip in ips if not ip.startswith(("127.", "169.254."))}
    return [f"http://{ip}:{port}" for ip in sorted(ips)]


RELAY = Relay()


class Handler(SimpleHTTPRequestHandler):
    server_version = "NeuroLink/1.0"
    web_root = "."
    port = 8765

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=self.web_root, **kwargs)

    # ---- helpers ---------------------------------------------------------
    def log_message(self, fmt, *args):  # quieter: skip static files and polls
        line = fmt % args
        if "/api/" in line and "/poll" not in line:
            sys.stderr.write(f"[{self.log_date_time_string()}] {line}\n")

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")

    def _json(self, status: int, payload: dict):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self._cors()
        self.end_headers()
        self.wfile.write(body)

    def _body(self) -> dict:
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > 64 * 1024:
            return {}
        try:
            data = json.loads(self.rfile.read(length).decode("utf-8"))
            return data if isinstance(data, dict) else {}
        except (ValueError, UnicodeDecodeError):
            return {}

    def end_headers(self):
        # Always load the newest build (index.html, main.dart.js, ...).
        if not self.path.startswith("/api/"):
            self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    # ---- routing ---------------------------------------------------------
    def do_OPTIONS(self):
        self.send_response(HTTPStatus.NO_CONTENT)
        self._cors()
        self.end_headers()

    def do_GET(self):
        url = urlparse(self.path)
        if url.path.startswith("/api/"):
            return self._api_get(url)
        # Unknown paths fall back to the app (so deep links still open it).
        local = self.translate_path(url.path)
        if url.path != "/" and not os.path.exists(local):
            self.path = "/index.html"
        return super().do_GET()

    def do_POST(self):
        url = urlparse(self.path)
        if not url.path.startswith("/api/"):
            return self._json(404, {"error": "not found"})
        parts = [p for p in url.path.split("/") if p][1:]  # drop "api"
        body = self._body()
        try:
            if parts == ["rooms"]:
                return self._json(200, {"code": RELAY.create_room()})
            if len(parts) == 3 and parts[0] == "rooms":
                code, action = parts[1], parts[2]
                if action == "join":
                    name = str(body.get("name") or "").strip()[:MAX_NAME] or "Guest"
                    mode = str(body.get("mode") or "deaf")
                    if mode not in MODES:
                        mode = "deaf"
                    member, room = RELAY.join(code, name, mode)
                    return self._json(
                        200,
                        {
                            "memberId": member["id"],
                            "name": member["name"],
                            "mode": member["mode"],
                            "room": room,
                        },
                    )
                if action == "send":
                    text = str(body.get("text") or "").strip()[:MAX_TEXT]
                    if not text:
                        return self._json(400, {"error": "empty message"})
                    msg = RELAY.send(code, str(body.get("memberId") or ""), text)
                    return self._json(200, {"message": msg})
                if action == "leave":
                    RELAY.leave(code, str(body.get("memberId") or ""))
                    return self._json(200, {})
        except KeyError:
            return self._json(404, {"error": "room not found"})
        except PermissionError:
            return self._json(403, {"error": "not a member of this room"})
        return self._json(404, {"error": "not found"})

    def _api_get(self, url):
        parts = [p for p in url.path.split("/") if p][1:]
        query = parse_qs(url.query)
        if parts == ["info"]:
            return self._json(200, {"lanUrls": lan_urls(self.port)})
        if len(parts) == 3 and parts[0] == "rooms" and parts[2] == "poll":
            try:
                after = int((query.get("after") or ["0"])[0])
            except ValueError:
                after = 0
            member = (query.get("member") or [""])[0]
            try:
                return self._json(200, RELAY.poll(parts[1], member, after))
            except KeyError:
                return self._json(404, {"error": "room not found"})
            except PermissionError:
                return self._json(403, {"error": "not a member of this room"})
            except (BrokenPipeError, ConnectionResetError):
                return None
        return self._json(404, {"error": "not found"})


def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    default_web = os.path.normpath(os.path.join(here, "..", "build", "web"))
    ap = argparse.ArgumentParser(description="NeuroLink web server and Connect relay")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--web", default=default_web, help="folder with the Flutter web build")
    args = ap.parse_args()

    web = os.path.abspath(args.web)
    if not os.path.isfile(os.path.join(web, "index.html")):
        sys.exit(f"No Flutter web build in {web}. Run: flutter build web")

    Handler.web_root = web
    Handler.port = args.port
    httpd = ThreadingHTTPServer((args.host, args.port), Handler)
    httpd.daemon_threads = True
    print(f"NeuroLink running: http://localhost:{args.port}", flush=True)
    if args.host in ("0.0.0.0", ""):
        for u in lan_urls(args.port):
            print(f"  Same Wi-Fi link: {u}", flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
