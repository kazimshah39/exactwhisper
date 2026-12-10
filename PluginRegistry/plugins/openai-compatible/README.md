# OpenAI Compatible

First-party ExactWhisper transcription executable for Apple Silicon, macOS 26+. It has no third-party dependencies. From the repository root, build it with Xcode 26:

```sh
workdir=$(mktemp -d)
xcrun swiftc -swift-version 6 -warnings-as-errors -O -target arm64-apple-macos26.0 \
  -o "$workdir/openai-compatible" \
  PluginRegistry/plugins/openai-compatible/OpenAICompatiblePlugin.swift \
  ExactWhisper/Plugins/CompatibleAPI.swift ExactWhisper/Plugins/SpeechRouteSupport.swift
```

Run the synthetic loopback check (no account, real key, app install, or app permissions needed):

```sh
/usr/bin/python3 -I PluginRegistry/plugins/openai-compatible/check.py "$workdir/openai-compatible"
```

## Connection

The host reads the selected key from Keychain only after checking workflow approval, the executable’s recorded hash, and its code signature. It hands the endpoint and key to that executable over private stdin. The executable is trusted to use the key for the selected request; it is not sandboxed. No manual or community plugin receives this extension.

This plugin uses the [v1 executable protocol](../../../Examples/README.md#speech-plugin-protocol-v1) with a dedicated top-level `connection` object. The host must supply `connection.endpoint` for this plugin and may supply `connection.apiKey`. Requests are limited to 16 KiB, including the final LF. The plugin has no default endpoint or key, does not look in the environment or settings for either, and does not use `settings` for configuration. Do not put real keys in shell commands, manifests, or fixtures. A host that sends only the original v1 fields cannot run this plugin.

Use the provider's exact POST URL, for example `https://api.openai.com/v1/audio/transcriptions`. HTTP is allowed only for loopback. No redirects, URL credentials, queries, or fragments. The host must present the configured audio destination for approval: the source registry's `destination: null` is a placeholder for this plugin's per-connection URL, not a claim that processing is on-device.

The service must accept multipart WAV, a `model` ID, `response_format=json`, and an optional base `language`. If the host supplies an API key, it is sent as a Bearer header. The registry lists `gpt-transcribe` and `whisper-1` as [OpenAI examples](https://developers.openai.com/api/reference/resources/audio/subresources/transcriptions/methods/create); choose any ID supported by the configured service. The executable does not query for models or run a connection probe. The service must return a JSON string field `text` (empty for silence).

Each run sends one completed WAV. It does not change or retain the host's WAV, run in the background, or print request data or provider errors. A compatible service can receive and retain the audio according to its own policies. This is source only; it is not a signed or notarized release.
