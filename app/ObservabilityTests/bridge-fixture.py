"""Local synthetic WebSocket peer for the debug SimulatorCapture client."""
import base64
import hashlib
import json
import secrets
import socketserver
import struct
import sys
import threading
import time
from pathlib import Path

TOKEN = secrets.token_hex(16)
PIXEL = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMwj3ICAAGfANTcf3QtAAAAAElFTkSuQmCC"
)
GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
LOCK = threading.Lock()
ATTEMPTS = {"camera": 0, "voice": 0}


class Bridge(socketserver.StreamRequestHandler):
    def handle(self):
        self.connection.settimeout(10)
        self.rfile.readline()
        headers = {}
        while line := self.rfile.readline():
            if line == b"\r\n":
                break
            name, _, value = line.partition(b":")
            headers[name.lower()] = value.strip()
        key = headers[b"sec-websocket-key"].decode()
        accept = base64.b64encode(hashlib.sha1((key + GUID).encode()).digest())
        self.wfile.write(
            b"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\n"
            b"Upgrade: websocket\r\nSec-WebSocket-Accept: " + accept + b"\r\n\r\n"
        )
        _, length = self.rfile.read(2)
        size = length & 127
        if size >= 126 or not length & 128:
            return
        mask = self.rfile.read(4)
        data = bytes(byte ^ mask[index % 4] for index, byte in enumerate(self.rfile.read(size)))
        token, mode, *_ = data.decode().split(" ")
        if token != TOKEN or mode not in ATTEMPTS:
            return
        with LOCK:
            ATTEMPTS[mode] += 1
            first = ATTEMPTS[mode] == 1
        if mode == "camera":
            if first:
                self.frame(1, b"denied")
            else:
                self.frame(2, PIXEL)
                self.frame(1, b"bottle")
            time.sleep(12)
        elif first:
            self.voice(recording=False, transcript="", failed=True, failure="permission")
            time.sleep(1)
        else:
            self.voice(recording=True, transcript="OBS_PRIVATE_VOICE_SENTINEL", failed=False)
            time.sleep(0.5)

    def frame(self, opcode, data):
        length = bytes([len(data)]) if len(data) < 126 else b"\x7e" + struct.pack("!H", len(data))
        self.wfile.write(bytes([0x80 | opcode]) + length + data)

    def voice(self, **update):
        self.frame(2, json.dumps(dict(level=0.25, final=False, **update)).encode())


with socketserver.ThreadingTCPServer(("127.0.0.1", 0), Bridge) as server:
    server.daemon_threads = True
    Path(sys.argv[1]).write_text(json.dumps(dict(port=server.server_address[1], token=TOKEN)))
    server.serve_forever()
