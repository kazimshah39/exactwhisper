"""Black-box check of the standalone executable against the existing loopback fixture."""
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
from threading import Thread
import wave


fixture = runpy.run_path(str(Path(__file__).resolve().parents[3] / "Examples/compatible-speech-fixture.py"))


class Handler(fixture["Handler"]):
    def do_GET(self):
        self.server.requests.append(("GET", self.path))
        super().do_GET()

    def do_POST(self):
        self.server.requests.append(("POST", self.path))
        super().do_POST()


def check(binary, audio, endpoint):
    with wave.open(str(audio), "wb") as recording:
        recording.setparams((1, 2, 16_000, 0, "NONE", "not compressed"))
        recording.writeframes(b"\0" * 3200)
    original = audio.read_bytes()
    key = fixture["KEY"]
    request = {
        "version": 1, "audioPath": str(audio), "model": fixture["MODEL"], "language": "tr-TR",
        "settings": {"endpoint": endpoint + "/must-not-receive-audio", "apiKey": "ignored-fixture-setting"},
    }
    failure = {"error": "transcription_failed"}
    invalid = {"error": "invalid_request"}

    def run(expected, wire=None, **overrides):
        if wire is None:
            wire = json.dumps(request | overrides).encode() + b"\n"
        result = subprocess.run([str(binary)], input=wire, capture_output=True, timeout=10,
                                env={"LANG": "en_US.UTF-8", "OPENAI_API_KEY": "ignored-fictional-env"}, cwd="/")
        assert result.returncode == 0 and not result.stderr
        assert result.stdout.endswith(b"\n") and result.stdout.count(b"\n") == 1
        assert key.encode() not in result.stdout
        assert json.loads(result.stdout) == {"version": 1, **expected}

    def connected(path):
        return {"endpoint": endpoint + path, "apiKey": key}

    run({"text": "Fixture checked Bearer, language, and WAV bytes."}, connection=connected("/assert-auth-and-language"))
    run({"text": "Bearer [redacted]"}, connection=connected("/echo-key"))
    automatic = {k: v for k, v in request.items() if k != "language"}
    automatic["connection"] = {"endpoint": endpoint + "/silence"}
    wire = json.dumps(automatic).encode().ljust(16_383) + b"\n"
    run({"text": ""}, wire=wire)  # The connector's full request limit, including LF.
    for path in ("/redirect", "/failure", "/malformed", "/oversize"):
        run(failure, connection=connected(path))
    run(invalid)  # A URL in settings is not a connection.
    run(invalid, connection={"apiKey": key})
    run(invalid, audioPath="relative.wav", connection=connected("/assert-auth-and-language"))
    run(invalid, wire=b"{}\n{}\n")
    run(invalid, wire=b" " * 16_384 + b"\n")
    run(failure, connection={"endpoint": "http://example.invalid/transcriptions"})
    invalid_audio = audio.with_suffix(".invalid.wav")
    invalid_audio.write_bytes(b"not a WAV")
    run(failure, audioPath=str(invalid_audio), connection=connected("/assert-auth-and-language"))
    assert audio.read_bytes() == original


def main():
    binary = Path(sys.argv[1]).resolve(strict=True)
    with tempfile.TemporaryDirectory() as temporary, fixture["ThreadingHTTPServer"](("127.0.0.1", 0), Handler) as server:
        server.requests = []
        server.redirect_hits = 0
        worker = Thread(target=server.serve_forever)
        worker.start()
        try:
            check(binary, Path(temporary) / "synthetic take.wav", f"http://localhost:{server.server_port}")
            assert server.requests == [("POST", path) for path in (
                "/assert-auth-and-language", "/echo-key", "/silence", "/redirect", "/failure", "/malformed", "/oversize",
            )]
            assert server.redirect_hits == 0
        finally:
            server.shutdown()
            worker.join()
    print("OpenAI Compatible loopback check passed.")


if __name__ == "__main__":
    main()
