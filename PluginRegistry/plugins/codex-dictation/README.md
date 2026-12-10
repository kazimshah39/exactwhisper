# Codex Dictation for ExactWhisper

An **experimental** speech plugin for Apple Silicon and macOS 26. It sends one finished WAV directly to `https://chatgpt.com/backend-api/transcribe`, using a file-backed Codex sign-in. There’s no model download, intermediary server, or separate API key. This is not an official OpenAI plugin, and OpenAI does not offer this private endpoint as a supported third-party API. It may stop working or be unavailable for your account. Use Apple Speech for offline recognition or OpenAI Compatible for a documented API.

## Set up from Discover

1. Sign in to [Codex](https://developers.openai.com/codex/auth) with ChatGPT and use file-backed credential storage. This plugin reads only the access token and optional account ID from `~/.codex/auth.json`. Keychain-only, API-key, external-token, and older files without an explicit ChatGPT mode are not supported. If the sign-in is rejected, sign in again with Codex; the plugin never refreshes or changes credentials.
2. In **Settings → Plugins → Discover**, search for **Codex Dictation**, open its details, and click **Install Plugin**. If you already imported a copy from a file, remove it under **Installed** first, then install from Discover and reselect the new copy in your workflows.
3. In **Workflows**, create or edit a shortcut, select **Codex Dictation · ChatGPT (experimental)**, then click **Save Workflow**. The note beside Save explains that saving allows that shortcut to send recordings to ChatGPT. Installing the plugin does not send audio. To stop uploads, disable the shortcut, choose an offline engine, or turn off uploads in **More Options**.

If Codex uses another home directory, set `{"codexHome":"/absolute/path/to/codex-home"}` under **Plugin Settings…**. This is a directory path, not a credential. ExactWhisper does not pass terminal environment variables to plugins. For the terminal sign-in check, set `CODEX_HOME` to that same absolute directory. An invalid path does not fall back to the default account.

## Build from source

Run `PluginRegistry/plugins/codex-dictation/build.sh` to build a local executable and manifest in `build/codex-dictation/`. To check the sign-in file without uploading anything, run `build/codex-dictation/codex-dictation --check-sign-in`. Import the manifest under **Settings → Plugins → Installed → Install from File…**. For a new local build, use a new output folder; don’t replace an installed executable in place.

## What leaves the Mac

After an approved workflow finishes recording, the plugin sends the WAV, authentication headers, and the workflow’s spoken language if set (for example, `en` for **English**). **Automatic / System** sends no language hint. The service may ignore the hint; it does not lock the output language. The plugin does not send a model, dictionary, transcript history, or refresh tokens. There is no streaming, translation, redirect following, or automatic retry by the plugin. It does not log audio, text, provider bodies, or secrets. Audio already sent cannot be recalled. ExactWhisper handles formatting, paste, and failure recovery separately. The plugin's cap is 20 MB per take and 64 KiB per response; the service may have other limits.

## Reference and artwork

- [Codex backend request](https://github.com/openai/codex/blob/ebdbe3232046b7a8d124b265fdd774a47b98798e/codex-rs/backend-client/src/client.rs#L513-L547) and [multipart test](https://github.com/openai/codex/blob/ebdbe3232046b7a8d124b265fdd774a47b98798e/codex-rs/backend-client/src/client_request_tests.rs#L24-L63) confirm a single `file` part and a bounded `text` response. The [documented Sign in with ChatGPT preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) excludes transcription. The documented [OpenAI speech-to-text API](https://developers.openai.com/api/docs/guides/speech-to-text) is a separate product.
- Read [codex-asr](https://github.com/Wangnov/codex-asr/blob/e6ecdba0276e6a4e612c2dd61923bb23c20f48c7/src/lib.rs) and [codex-voice](https://github.com/dmmeteo/codex-voice/blob/956d6b299f13b02a7ad036a619568e1740a2ee67/src/audio/client.rs) as references for the optional `language` part, not as dependencies. This plugin does not expose a relay, configurable upstream, desktop-client impersonation, or provider response bodies.
- [Codex Dictation for TypeWhisper v0.1.7](https://github.com/kazimshah39/codex-dictation-typewhisper/tree/db64620f4243e89dd2d203350a075a86562629f1) is the user-flow reference. No runtime source was copied. Its GPL-3.0-only icon is reused only in the user's local build, under ignored `build/LocalBrand/Codex.xcassets/`. No artwork is included in tracked source or the plugin executable; builds without that asset use a native terminal symbol.
