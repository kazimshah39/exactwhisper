# Cohere Transcribe 2 Nano (Local)

Syllaroute's first-party offline speech plugin, ID `61d6bab4-98bc-406a-b0fe-698df6d58419`, model `cohere-transcribe-2-nano-q8_0`. Apple Silicon and macOS 26+. The catalog executable takes one [v1 request](../../../Examples/README.md#speech-plugin-protocol-v1), runs locally, and exits. It does not start a server or download anything. No credentials, audio upload, transcript history, or extra process to keep running. It uses the host's PCM format (16 kHz mono, signed 16-bit WAV), does not modify the input, and returns plain verbatim text without timestamps. The model performs automatic language detection if `language` is omitted. Locales such as `en-US` are passed as their base language; unsupported languages (including Turkish) fail rather than silently switching languages. All-zero PCM returns an empty transcript without loading the model.

## Build from source

From the Syllaroute repo root, with Xcode and CMake 3.19 or later installed:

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

Use [cohere-model-files.json](cohere-model-files.json) as-is. The source is `cstr/cohere-transcribe-2.0-nano-GGUF`, pinned to revision `3288e3c84a0c6deb017035da4ff25406c2874f4e`. The [Hugging Face tree API at that revision](https://huggingface.co/api/models/cstr/cohere-transcribe-2.0-nano-GGUF/tree/3288e3c84a0c6deb017035da4ff25406c2874f4e) reports the exact Q8_0 length and LFS object SHA-256. The pinned download also reports that length in `x-linked-size` and the same hash in `x-linked-etag`. The downloaded file independently matched both: 504,498,240 bytes with SHA-256 `190d17c4cc5eb57cea55d4b8dae41ec1c033c6f7e8a7bd1efcd526d0cc4e9037`. Only Q8_0 was downloaded. Follow the Hugging Face HTTPS delivery redirect; do not save or allowlist its expiring CDN URL. The host verifies size and SHA-256 before making the model ready and supplies the verified file's absolute path in `settings.modelPath`. The plugin checks the local file type, length, and GGUF magic, not the hash on each take. This relies on host-managed model storage; do not hand it an unverified file.

- **Model:** Cohere Labs' [original checkpoint card](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/blob/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8/README.md) and `cstr`'s [Q8_0 conversion card](https://huggingface.co/cstr/cohere-transcribe-2.0-nano-GGUF/blob/3288e3c84a0c6deb017035da4ff25406c2874f4e/README.md) identify the model and GGUF conversion as [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0). The weight file is downloaded directly from the converter's repository, not distributed in the catalog binary. Credit Cohere Labs for the checkpoint and `cstr` for the quantized GGUF; retain the source links and license.
- **Code:** [Plugin license](LICENSE), [CrispASR MIT license](https://github.com/CrispStrobe/CrispASR/blob/328e046a018610c4ac0354b1cc0d6fe2a9694f8e/LICENSE), [CrispASR third-party notices](https://github.com/CrispStrobe/CrispASR/blob/328e046a018610c4ac0354b1cc0d6fe2a9694f8e/THIRD_PARTY_NOTICES.txt), and [ggml MIT license](https://github.com/CrispStrobe/ggml/blob/1c9bc9943061adb75142f0b1385f779c76379539/LICENSE). These code notices are embedded in the executable; upstream notices also list components not compiled into this plugin.

## Test the protocol

With `model` set to the absolute path to the verified GGUF and `audio` set to a real 16 kHz mono PCM WAV:

```sh
plugin="$PWD/build/cohere-local/objects/cohere-local"
jq -nc --arg audio "$audio" --arg model "$model" \
  '{version:1,audioPath:$audio,model:"cohere-transcribe-2-nano-q8_0",settings:{modelPath:$model}}' |
  (cd / && /usr/bin/time -p /usr/bin/env -i LANG=en_US.UTF-8 \
    /usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*) (deny process-fork)' "$plugin")
```

The process returns one JSON line on stdout; diagnostics and wall time go to stderr. Time the first process launch separately from repeats: every invocation loads the model, but later invocations may benefit from macOS file and Metal caches. This measures the plugin, not microphone capture, app insertion, or route switching. It also excludes the one-time download and host verification.

### Verification

Catalog validation passed. Local QA used the existing Developer ID identity for team `FF33RHF3AX` with hardened runtime, then `codesign --verify --strict`. The signed artifact is one thin arm64 Mach-O executable (min macOS 26.0), **7,410,304 bytes** (7.07 MiB; cap 16 MiB). `otool -L` lists only system Foundation, CoreFoundation, Accelerate, Metal, MetalKit, libc++, libobjc and libSystem, with no `LC_RPATH`. `otool -l` shows the embedded shaders and license sections. The QA artifact is not notarized or published.

On an M4 Pro with macOS 26.7.3 and Xcode 26.5, the first invocation of this build took **5.59 s** for the 10.02 s [English WAV](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/blob/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8/tests/audio/en_us-1671__row_000110.wav) and matched the published verbatim transcript. The Metal log reported 4.24 s loading 37 libraries from embedded source and confirmed `MTL0`. The same WAV took 0.24 s on a fresh process with caches warm and 0.23 s with automatic language detection. The 23.70 s [French WAV](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano/blob/5c711e69110b7a9759876fe2e1ad4d831ab7bdc8/tests/audio/fr_fr-1735__row_000425.wav) produced French text in 0.42 s, with some proper names misheard. The model had just been verified from disk; no cold-reboot or disk-cache-eviction claim. These timings are for one Mac, not a guarantee for older hardware or maximum-length recordings.

The signed binary ran from `/` with only `LANG=en_US.UTF-8`, with network and process forks denied by the test sandbox. Tested fixture hashes did not change. Exact silence, a truncated WAV, unsupported language, wrong model ID, relative/missing/wrong-size model paths, malformed version, multi-line and oversize requests returned the expected single JSON lines. No app/UI or daily install was used.
