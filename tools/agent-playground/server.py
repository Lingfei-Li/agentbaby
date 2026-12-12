"""Serve the localhost UI and serialize requests to its private Swift process."""

import argparse
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parent
FILES = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
}
MAX_REQUEST_BYTES = 16_384


class Handler(BaseHTTPRequestHandler):
    def respond(self, status, kind, body):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'",
        )
        self.end_headers()
        self.wfile.write(body)

    def json_response(self, status, data):
        self.respond(status, "application/json", json.dumps(data).encode())

    def valid_host(self):
        return self.headers.get("Host") in self.server.hosts

    def do_GET(self):
        if not self.valid_host():
            self.send_error(HTTPStatus.FORBIDDEN)
        elif self.path in FILES:
            file, kind = FILES[self.path]
            self.respond(HTTPStatus.OK, kind, (ROOT / file).read_bytes())
        else:
            self.send_error(HTTPStatus.NOT_FOUND)

    def do_POST(self):
        if not self.valid_host() or self.headers.get("Origin") not in self.server.origins:
            self.json_response(HTTPStatus.FORBIDDEN, {"error": "Open the playground directly on localhost."})
            return
        if self.path != "/api/playground":
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length <= 0 or length > MAX_REQUEST_BYTES or self.headers.get_content_type() != "application/json":
                raise ValueError
            payload = json.loads(self.rfile.read(length))
            if not isinstance(payload, dict) or payload.get("action") not in ("state", "send", "undo", "reset"):
                raise ValueError
            if payload["action"] == "send":
                message = payload.get("text")
                selections = payload.get("composerSelections", [])
                if not isinstance(message, str) or not 1 <= len(message.strip()) <= 1200:
                    raise ValueError
                if not isinstance(selections, list) or len(selections) > 8 or not all(
                    isinstance(item, str) and 1 <= len(item) <= 64 for item in selections
                ):
                    raise ValueError
        except (ValueError, UnicodeError):
            self.json_response(HTTPStatus.BAD_REQUEST, {"error": "Invalid playground request."})
            return

        bridge = self.server.bridge
        try:
            bridge.stdin.write(json.dumps(payload, allow_nan=False) + "\n")
            bridge.stdin.flush()
            result = json.loads(bridge.stdout.readline())
        except (OSError, ValueError):
            self.json_response(HTTPStatus.BAD_GATEWAY, {"error": "The Swift playground stopped. Restart the launcher."})
            return
        status = HTTPStatus.BAD_REQUEST if result.get("error") else HTTPStatus.OK
        self.json_response(status, result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bridge", type=Path)
    parser.add_argument("state_dir", type=Path)
    parser.add_argument("--port", type=int, default=3000)
    args = parser.parse_args()
    with HTTPServer(("127.0.0.1", args.port), Handler) as server:
        port = server.server_port
        server.hosts = {f"localhost:{port}", f"127.0.0.1:{port}"}
        server.origins = {f"http://{host}" for host in server.hosts}
        with subprocess.Popen(
            [str(args.bridge.resolve()), str(args.state_dir)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        ) as bridge:
            server.bridge = bridge
            print(f"Open http://localhost:{port} on this Mac. Press Ctrl+C to stop.")
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass
            finally:
                if bridge.poll() is None:
                    bridge.terminate()


if __name__ == "__main__":
    main()
