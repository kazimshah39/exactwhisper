# ExactWhisper Parakeet TDT 0.6B v3

A first-party Apple Silicon speech plugin. The executable uses the system Core ML runtime and [FluidAudio v0.17.5](https://github.com/FluidInference/FluidAudio/tree/0b1f46289fe27d95b5e66ad8be46e64f5ee02ae7). It transcribes locally and neither downloads models nor writes or retains audio or transcripts. No account, API key, remote fallback, or service process. See [notices](NOTICE.md) for the code, weights, and conversion licenses.

## Build and sign

From the repository root on an Apple Silicon Mac with macOS 26 and Xcode 26 (Swift 6.2 or newer):

```sh
plugin=PluginRegistry/plugins/parakeet
scratch="$PWD/build/parakeet/swiftpm"
swift package --package-path "$plugin" --scratch-path "$scratch" resolve
swift build --package-path "$plugin" --scratch-path "$scratch" \
  --disable-automatic-resolution --configuration release --arch arm64 \
  --product exactwhisper-parakeet -Xlinker -dead_strip
binary="$scratch/arm64-apple-macosx/release/exactwhisper-parakeet"
/usr/bin/lipo -archs "$binary"
/usr/bin/otool -L "$binary"
python3 scripts/plugin_catalog.py validate
```

Both the manifest and lockfile pin FluidAudio to the reviewed commit. SwiftPM resolution may fetch the checksum-pinned upstream NeMo archive even though its trait is disabled. NeMo is not linked. SwiftPM also stages resources for unrelated FluidAudio features; Parakeet does not use them, and they must not be shipped. The catalog ships only the executable, not a SwiftPM build directory or model archive. For a local signed fixture:

```sh
python3 scripts/plugin_catalog.py package \
  PluginRegistry/community-v1/aa5b5f2d-069d-4517-b4e9-51379af85bf7.json \
  "$binary" 1.0.0 --identity '<ExactWhisper Developer ID Application identity>' \
  --out build/parakeet/qa-package --qa
```

The existing [maintainer release workflow](../../README.md#maintainer-release-not-performed-by-ci) covers hardened runtime signing, the 16 MiB limit, notarization, and catalog SHA-256. The QA fixture is not public release metadata. Keep the license and notices with any release; the packager does not upload them or publish the binary.

## Model files and invocation

[model-files.json](model-files.json) lists all 21 direct Hugging Face files, pinned by revision, integer byte count, and SHA-256 (483,105,645 bytes total). Download and verify these files before use and preserve each relative `path`, including the directory layout inside each `.mlmodelc`. Use the direct file URLs as listed; Hugging Face may redirect a file transfer to its storage CDN. No archive needs to be extracted. The approved set uses `Encoder.mlmodelc` and `JointDecisionv3.mlmodelc`, not `Encoder_v2.mlmodelc` or `JointDecision.mlmodelc`. Do not add unrelated model variants to the directory.

Use the [v1 executable protocol](../../../Examples/README.md#speech-plugin-protocol-v1) with model ID `parakeet-tdt-0.6b-v3`. The host supplies exactly the local model root as the non-secret `settings.modelPath`; it must be absolute. There is no fallback to the current working directory, a user cache, or a download. `audioPath` is the absolute path of the host-owned PCM WAV. The plugin reads the WAV in memory. It emits one v1 JSON line on stdout, including empty text for digital silence or a short error code for failure. The existing host owns timing, cancellation, and WAV removal.

Omit `language` for automatic recognition. An explicitly supported language such as `en-US` or `fr-FR` is used as a writing-script hint, not a forced language. This model covers 25 European languages; Turkish is not supported. An unsupported explicit language returns `unsupported_language`; use Automatic only for languages the model covers. There is no dictionary or translation step in the executable.

For direct QA, feed the signed executable a single LF-terminated JSON request, then close stdin:

```json
{"version":1,"audioPath":"/absolute/path/to/fixture.wav","model":"parakeet-tdt-0.6b-v3","settings":{"modelPath":"/absolute/path/to/verified/model-directory"}}
```

The plugin has no network-dependent transcription path. Verify with a synthetic WAV and an egress-denied process (for example, `/usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)'` on the QA Mac). Measure a fresh process from launch to exit, including Core ML model loading; compare it against the host's 60-second deadline, not a warm inference-only benchmark.

### Local QA result

- On an M4 Pro with macOS 26.7.3 and Xcode 26.5, a 2.77-second synthetic WAV returned `Local dictation works without an internet connection.` with networking denied. The first process using the staged model took 15.87 seconds; two subsequent fresh processes took 0.210 and 0.207 seconds with OS caches available. This was not a cold boot or an insertion-latency test.
- The signed QA executable was 9,788,560 bytes (9.34 MiB). It passed strict Developer ID signature verification, was arm64-only with a macOS 26.0 minimum, and linked only macOS system libraries. The WAV was unchanged. Silence, missing model files, unsupported language, invalid WAV and malformed requests gave one v1 JSON reply and no stderr.
- A separate harness using the actual host `PluginSpeech` launch/exchange code also got the correct result with networking denied. The desktop UI, public catalog installation, and notarization were not tested here.
