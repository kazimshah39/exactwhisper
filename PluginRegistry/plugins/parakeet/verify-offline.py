#!/usr/bin/env python3
"""Run all six native Parakeet models against the local speech QA fixtures."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time


MODELS = {
    "parakeet-tdt-0.6b-v3": ("model-files.json", "parakeet-tdt-0.6b-v3-coreml"),
    "parakeet-ultra": ("parakeet-ultra-model-files.json", "parakeet-ultra"),
    "parakeet-tdt-0.6b-v2": ("parakeet-v2-model-files.json", "parakeet-v2"),
    "fluid-speech-pro": ("fluid-speech-pro-model-files.json", "fluid-speech-pro"),
    "fluid-speech-mini": ("fluid-speech-mini-model-files.json", "fluid-speech-mini"),
    "nemotron-3.5-asr-streaming-0.6b": ("nemotron-streaming-model-files.json", "nemotron-streaming"),
}
NEMOTRON = "nemotron-3.5-asr-streaming-0.6b"
OFFLINE = ["/usr/bin/sandbox-exec", "-p", "(version 1) (allow default) (deny network*)"]


def sha256(path):
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def run(binary, request):
    original = sha256(Path(request["audioPath"]))
    start = time.monotonic()
    reply = subprocess.run(
        [*OFFLINE, binary],
        input=json.dumps(request) + "\n",
        text=True,
        capture_output=True,
        timeout=60,
    )
    elapsed = time.monotonic() - start
    assert reply.returncode == 0 and not reply.stderr, reply
    assert reply.stdout.endswith("\n") and reply.stdout.count("\n") == 1, reply
    assert sha256(Path(request["audioPath"])) == original, "The plugin changed the WAV"
    payload = json.loads(reply.stdout)
    assert payload.get("version") == 1, payload
    print(f'{request["model"]:35} {str(request.get("language", "auto")):>6} {elapsed:6.2f}s {payload}', flush=True)
    return payload


def check_text(binary, make_request, model, language, fixture, words):
    reply = run(binary, make_request(model, language, fixture))
    tokens = set(re.findall(r"\w+", reply.get("text", "").casefold()))
    assert "error" not in reply and set(words) <= tokens, reply


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("models", type=Path, help="Directory with one child folder per staged model")
    parser.add_argument("v3_model", type=Path, help="Existing verified v3 model directory")
    parser.add_argument("fixtures", type=Path, help="Tests/Speech fixture directory with en.wav, fr.wav, tr.wav and silence.wav")
    parser.add_argument("--model", choices=MODELS, action="append", help="Run only this model (repeatable)")
    args = parser.parse_args()
    configured = {model: (args.models / folder).resolve() for model, (_, folder) in MODELS.items()}
    configured["parakeet-tdt-0.6b-v3"] = args.v3_model.resolve()
    binary = args.binary.resolve()
    selected = args.model or list(MODELS)

    def request(model, language=None, fixture="en.wav"):
        payload = dict(version=1, model=model, audioPath=str((args.fixtures / fixture).resolve()),
                       settings=dict(modelPath=str(configured[model])))
        if language is not None:
            payload["language"] = language
        return payload

    process = subprocess.run([*OFFLINE, "/usr/bin/curl", "--max-time", "4", "-fsSI", "https://huggingface.co"], capture_output=True)
    assert process.returncode != 0, "The offline profile unexpectedly allowed HTTPS"
    for model in selected:
        pin = Path(__file__).with_name(MODELS[model][0])
        for file in json.loads(pin.read_text()):
            asset = configured[model] / file["path"]
            assert asset.stat().st_size == file["bytes"] and sha256(asset) == file["sha256"], asset
        check_text(binary, request, model, None, "en.wav", ["meeting", "tomorrow", "calendar"])
        if model in ("parakeet-tdt-0.6b-v3", "parakeet-ultra", "fluid-speech-pro"):
            check_text(binary, request, model, "fr_FR", "fr.wav", ["demain", "calendrier"])
        if model == NEMOTRON:
            check_text(binary, request, model, "tr_TR", "tr.wav", ["merhaba", "toplantıyı", "takvime"])
            check_text(binary, request, model, None, "tr.wav", ["merhaba", "toplantıyı", "takvime"])
        assert run(binary, request(model, "en_US", "silence.wav")).get("text") == ""
        unsupported = "el" if model == NEMOTRON else "tr"
        assert run(binary, request(model, unsupported)).get("error") == "unsupported_language"
        with tempfile.TemporaryDirectory() as empty:
            missing = request(model)
            missing["settings"]["modelPath"] = empty
            assert run(binary, missing).get("error") == "model_unavailable"


if __name__ == "__main__":
    main()
