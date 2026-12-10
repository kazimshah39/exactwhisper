# Codex Dictation for ExactWhisper

An **experimental, manual-install** speech plugin for Apple Silicon and macOS 26. It sends one finished WAV directly to `https://chatgpt.com/backend-api/transcribe`, using a file-backed Codex sign-in. There’s no model download, intermediary server, or separate API key. This is not an official OpenAI plugin, and OpenAI does not offer this private endpoint as a supported third-party API. It may stop working or be unavailable for your account. Use Apple Speech for offline recognition or OpenAI Compatible for a documented API.

## Set up

1. Sign in to [Codex](https://developers.openai.com/codex/auth) with ChatGPT and use file-backed credential storage. This plugin reads only the access token and optional account ID from `~/.codex/auth.json`. Keychain-only, API-key, external-token, and older files without an explicit ChatGPT mode are not supported. If the sign-in is rejected, sign in again with Codex; the plugin never refreshes or changes credentials.
2. From the ExactWhisper repo, run `PluginRegistry/plugins/codex-dictation/build.sh`. It builds a locally signed executable and an absolute-path manifest in `build/codex-dictation/`. Keep both in place. To build another copy, pass a new output folder and review the new manifest; do not replace an installed executable in place.
3. To check the local file without uploading anything, run `build/codex-dictation/codex-dictation --check-sign-in`. This only checks that the local sign-in can be read, not whether the account can transcribe.
4. In **Settings → Plugins → Installed → Install from File…**, open `build/codex-dictation/manifest.json`. In **Workflows**, create or edit a shortcut, select **Codex Dictation · ChatGPT (experimental)**, then click **Save Workflow**. The note beside Save explains that saving allows that shortcut to send recordings to ChatGPT. Installing the plugin does not send audio. To stop uploads, disable the shortcut, choose an offline engine, or turn off uploads in **More Options**.

If Codex uses another home directory, set `{"codexHome":"/absolute/path/to/codex-home"}` under **Plugin Settings…**. This is a directory path, not a credential. ExactWhisper does not pass terminal environment variables to plugins. For the terminal sign-in check, set `CODEX_HOME` to that same absolute directory. An invalid path does not fall back to the default account.

## What leaves the Mac

The plugin sends the WAV and authentication headers only after an approved workflow finishes recording. It does not send language, model, dictionary, transcript history, or refresh tokens. The service determines the output language. There is no streaming, translation, redirect following, or automatic retry by the plugin. It does not log audio, text, provider bodies, or secrets. Audio already sent cannot be recalled. ExactWhisper handles formatting, paste, and failure recovery separately. The plugin's cap is 20 MB per take and 64 KiB per response; the service may have other limits.

## API support and local artwork

The [documented Sign in with ChatGPT preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) excludes transcription. The documented [OpenAI speech-to-text API](https://developers.openai.com/api/docs/guides/speech-to-text) is a separate product.
This plugin does not expose a relay, configurable upstream, desktop-client impersonation, or provider response bodies.
No artwork is included in tracked source or the plugin executable; builds without that asset use a native terminal symbol. This plugin is not in the public catalog.
