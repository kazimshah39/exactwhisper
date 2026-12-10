#!/usr/bin/env python3
"""Loopback-only compatibility check. Never performs recognition, logs, or saves the request."""
from email import policy
from email.parser import BytesParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from threading import Event


KEY = "fixture-key-not-a-credential"
MODEL = "fixture-model"
MAX_BYTES = 24_010_000
ACTIVE = Event()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_GET(self):
        if self.path == "/ready":
            self.reply(200, {"active": ACTIVE.is_set()})
        elif self.path == "/redirect-probe":
            self.reply(200, {"redirect_hits": self.server.redirect_hits})
        else:
            self.reply(404, {})

    def do_POST(self):
        if self.path == "/must-not-receive-audio":
            self.server.redirect_hits += 1
            self.reply(200, {"text": "unexpected redirect"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            content_type = self.headers.get("Content-Type", "")
            if not 0 < length <= MAX_BYTES or not content_type.startswith("multipart/form-data; boundary="):
                raise ValueError()
            body = self.rfile.read(length)
            mime = BytesParser(policy=policy.default).parsebytes(
                b"Content-Type: " + content_type.encode("ascii") + b"\r\n\r\n" + body
            )
            parts = {part.get_param("name", header="content-disposition"): part for part in mime.iter_parts()}
            values = {name: part.get_payload(decode=True) for name, part in parts.items()}
            audio = values["file"]
            if (set(values) - {"file", "model", "language", "response_format"}
                    or parts["file"].get_filename() != "dictation.wav"
                    or parts["file"].get_content_type() != "audio/wav"
                    or len(audio) < 44 or audio[:4] != b"RIFF" or audio[8:12] != b"WAVE"
                    or values["model"] != MODEL.encode() or values["response_format"] != b"json"):
                raise ValueError()
            if self.path == "/v1/audio/transcriptions":
                if values.get("language") not in (None, b"en", b"tr", b"fr"):
                    raise ValueError()
                if self.headers.get("Authorization") not in (None, "Bearer " + KEY):
                    raise ValueError()
                self.reply(200, {"text": "Compatible fixture is working."})
            elif self.path == "/assert-auth-and-language":
                if (self.headers.get("Authorization") != "Bearer " + KEY
                        or self.headers.get("Cookie") is not None or values.get("language") != b"tr"
                        or len(audio) != 3244 or not audio.endswith(b"\0" * 3200)):
                    raise ValueError()
                self.reply(200, {"text": "Fixture checked Bearer, language, and WAV bytes."})
            elif self.path == "/silence":
                if self.headers.get("Authorization") is not None or "language" in values:
                    raise ValueError()
                self.reply(200, {"text": ""})
            elif self.path == "/echo-key":
                self.reply(200, {"text": self.headers.get("Authorization", "")})
            elif self.path == "/redirect":
                self.reply(307, {}, {"Location": "/must-not-receive-audio"})
            elif self.path == "/oversize":
                self.reply(200, {"text": "x" * 1_000_000}, include_length=False)
            elif self.path == "/malformed":
                self.reply(200, {"text": 42})
            elif self.path == "/failure":
                self.reply(401, {"error": KEY})
            elif self.path == "/stall":
                ACTIVE.set()
                self.connection.settimeout(10)
                try:
                    self.connection.recv(1)
                except OSError:
                    pass
                finally:
                    ACTIVE.clear()
            else:
                self.reply(404, {})
        except (KeyError, OSError, ValueError):
            self.reply(400, {})

    def reply(self, status, value, headers=None, include_length=True):
        try:
            body = json.dumps(value).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            if include_length:
                self.send_header("Content-Length", str(len(body)))
            for name, field in (headers or {}).items():
                self.send_header(name, field)
            self.end_headers()
            self.wfile.write(body)
        except OSError:
            pass


def main():
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.redirect_hits = 0
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
