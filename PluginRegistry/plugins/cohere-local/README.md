# Cohere Transcribe (Local)

ExactWhisper's first-party offline speech plugin, ID `61d6bab4-98bc-406a-b0fe-698df6d58419`. Apple Silicon and macOS 26+. Either model works independently. Nano is the recommended starting point with its smaller download; existing Nano workflows keep the same model ID.

| Model | Exact request ID | Download |
| --- | --- | ---: |
| Transcribe 2 Nano (Q8_0) | `cohere-transcribe-2-nano-q8_0` | 504 MB |
| Transcribe 2 (Q5_K) | `cohere-transcribe-2-q5_k` | 1.52 GB |

The catalog executable takes one [v1 request](../../../Examples/README.md#speech-plugin-protocol-v1), runs locally, and exits. It does not start a server or download anything. No credentials, audio upload, transcript history, or extra process to keep running. Both models use 16 kHz mono signed 16-bit PCM WAV, leave input untouched, and return verbatim text without timestamps. Omit `language` or use `auto` for automatic detection. Locale tags such as `en-US` are passed as their base language. Both models support Arabic, German, Greek, English, Spanish, French, Italian, Japanese, Korean, Dutch, Polish, Portuguese, Vietnamese, and Chinese. An unsupported language (including Turkish) returns `transcription_failed`, not a substitute language. With a valid model file and request, all-zero PCM returns an empty transcript without loading the model.

## Build from source

From the ExactWhisper repo root, with Xcode and CMake 3.19 or later installed:

```sh
mkdir -p build/cohere-local
git clone --depth 1 --branch v0.8.57 https://github.com/CrispStrobe/CrispASR.git build/cohere-local/CrispASR
git -C build/cohere-local/CrispASR submodule update --init --depth 1 -- ggml
cmake -S PluginRegistry/plugins/cohere-local -B build/cohere-local/objects \
  -DCMAKE_BUILD_TYPE=Release -DCRISPASR_SOURCE="$PWD/build/cohere-local/CrispASR"
cmake --build build/cohere-local/objects --target cohere-local --parallel
```

CMake checks [CrispASR v0.8.57](https://github.com/CrispStrobe/CrispASR/tree/328e046a018610c4ac0354b1cc0d6fe2a9694f8e) and its [ggml submodule](https://github.com/CrispStrobe/ggml/tree/1c9bc9943061adb75142f0b1385f779c76379539) against exact commits and checks for local changes at configure time. It compiles only the Cohere v2 backend and its required helpers from CrispASR. ggml and its Metal backend are static; ggml embeds shader source that is compiled at runtime through Apple's Metal framework. No downloaded runtime helpers, external shader files, third-party dylibs, backend modules, or other CrispASR engines. The ggml pipeline archive and optional debugger subprocess are disabled. The upstream backend may use CPU for work Metal cannot perform; there is no remote backup. Only the resulting `cohere-local` executable is passed to the [catalog signing tool](../../README.md#maintainer-release-not-performed-by-ci); the model is a separate download. Nothing here publishes a release.

## Model allowlist and notices

Use the pinned file lists as-is. The Hugging Face tree APIs report each exact size and LFS object SHA-256; the pinned download URLs also give those values in `x-linked-size` and `x-linked-etag`. Follow the HTTPS delivery redirects; do not save or allowlist their expiring CDN URLs.

- **Nano Q8_0:** [cohere-model-files.json](cohere-model-files.json) and [pinned tree](https://huggingface.co/api/models/cstr/cohere-transcribe-2.0-nano-GGUF/tree/3288e3c84a0c6deb017035da4ff25406c2874f4e). 504,498,240 bytes; SHA-256 `190d17c4cc5eb57cea55d4b8dae41ec1c033c6f7e8a7bd1efcd526d0cc4e9037`.
- **Transcribe 2 Q5_K:** [cohere-transcribe-2-model-files.json](cohere-transcribe-2-model-files.json) and [pinned tree](https://huggingface.co/api/models/cstr/cohere-transcribe-2.0-GGUF/tree/2965d8452a2b9f951439f66bc287ec469a4118af). 1,517,371,360 bytes; SHA-256 `f13ebce25f139a2cff7055b185a54238bc63f47f849ca41cedc5592a9761bb41`. This matches the conversion in [TypeWhisper's Cohere Local v1.2.0 release source](https://github.com/TypeWhisper/typewhisper-mac/blob/1a5f92391a35a4028e0a48e5f87a3232c99aebef/TypeWhisperPluginSDK/Plugins/CohereLocalPlugin/CohereLocalPlugin.swift#L95-L112); ExactWhisper does not use its server, VAD, or model default.

The build binds each exact model ID to the byte count in its own file list. The request must supply an ID in `model`, never a path or filename. The host verifies size and SHA-256 and passes the verified file's absolute path in `settings.modelPath`. The plugin checks that the path opens a regular file with the selected model's exact size and GGUF magic, not the hash on every take. Unknown IDs and swapped files are rejected; the plugin never guesses another model. This relies on host-managed storage: do not pass unverified files to the executable.

- **Models:** Cohere Labs' [Nano checkpoint](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/blob/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8/README.md) and [full checkpoint](https://huggingface.co/CohereLabs/cohere-transcribe-2.0), and `cstr`'s [Nano Q8_0](https://huggingface.co/cstr/cohere-transcribe-2.0-nano-GGUF/blob/3288e3c84a0c6deb017035da4ff25406c2874f4e/README.md) and [full Q5_K](https://huggingface.co/cstr/cohere-transcribe-2.0-GGUF/blob/2965d8452a2b9f951439f66bc287ec469a4118af/README.md) conversions are [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0). Weights are downloaded separately from the converter's repositories, not distributed in the binary. Credit Cohere Labs for the checkpoints and `cstr` for the GGUFs; retain the source links and license.
- **Code:** [Plugin license](LICENSE), [CrispASR MIT license](https://github.com/CrispStrobe/CrispASR/blob/328e046a018610c4ac0354b1cc0d6fe2a9694f8e/LICENSE), [CrispASR third-party notices](https://github.com/CrispStrobe/CrispASR/blob/328e046a018610c4ac0354b1cc0d6fe2a9694f8e/THIRD_PARTY_NOTICES.txt), and [ggml MIT license](https://github.com/CrispStrobe/ggml/blob/1c9bc9943061adb75142f0b1385f779c76379539/LICENSE). These code notices are embedded in the executable; upstream notices also list components not compiled into this plugin.

## Test the protocol

Set `audio` to the absolute path to a real 16 kHz mono PCM WAV. Use either exact model ID below and set `model_path` to the absolute path to the matching, verified GGUF:

```sh
plugin="$PWD/build/cohere-local/objects/cohere-local"
model_id=cohere-transcribe-2-nano-q8_0  # or cohere-transcribe-2-q5_k
model_path="$PWD/build/cohere-local/$model_id.gguf"
jq -nc --arg audio "$audio" --arg model "$model_id" --arg path "$model_path" \
  '{version:1,audioPath:$audio,model:$model,settings:{modelPath:$path}}' |
  (cd / && /usr/bin/time -p /usr/bin/env -i LANG=en_US.UTF-8 \
    /usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*) (deny process-fork)' "$plugin")
```

The process returns one JSON line on stdout; diagnostics and wall time go to stderr. Time the first process launch separately from repeats: every invocation loads the model, but later invocations may benefit from macOS file and Metal caches. This measures the plugin, not microphone capture, app insertion, or route switching. It also excludes the one-time download and host verification.

### Verification

Source registry validation passed. The QA artifact under `build/cohere-local/signed-qa-dual/` is one thin arm64 Mach-O executable (macOS 26.0+), **7,410,304 bytes** (7.07 MiB; cap 16 MiB). It passed `codesign --verify --strict` with Developer ID and hardened runtime. `otool` shows only system libraries, no `LC_RPATH`, and embedded shaders and notices. Nothing was notarized, published, or installed in the daily app.

QA ran on an M4 Pro with macOS 26.7.3 and Xcode 26.5. Both model files matched the exact pinned size and SHA-256 before testing. The signed executable ran from `/` with only `LANG=en_US.UTF-8`, and the test sandbox denied network and process forks. Both models matched the published verbatim transcript for the 10.02 s [English WAV](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/blob/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8/tests/audio/en_us-1671__row_000110.wav) and produced French text for the 23.70 s [French WAV](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/blob/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8/tests/audio/fr_fr-1735__row_000425.wav), with some proper names misheard. Fixture hashes did not change. The logs confirmed the Metal GPU (`MTL0`).

| Model | English first process | English repeat | English auto | French explicit | French auto |
| --- | ---: | ---: | ---: | ---: | ---: |
| Nano Q8_0 | 5.66 s | 0.23 s | 0.23 s | 0.38 s | 0.38 s |
| Transcribe 2 Q5_K | 1.12 s | 0.65 s | 0.54 s | 0.94 s | 1.02 s |

Wall times include process launch, model loading, and inference. Model verification had just read each file. Q5_K ran after Nano and could benefit from warm Metal caches, so compare repeats rather than using the first-launch values to rank the models. These are not cold-reboot or disk-cache-eviction measurements, and they do not cover older hardware or longer recordings.

For both models, exact silence produced empty text without starting the backend. Truncated WAV, unsupported language, swapped model files, unknown/missing/filename/path model IDs, missing/relative/symlink/wrong-size/wrong-magic model files, and malformed/oversize requests produced a single `transcription_failed` JSON line without starting the backend. QA logs are under `build/cohere-local/`.
