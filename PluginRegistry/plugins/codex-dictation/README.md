# Codex Dictation for ExactWhisper

An **experimental** speech plugin for Apple Silicon and macOS 26. It sends one finished WAV directly to `https://chatgpt.com/backend-api/transcribe`, using a file-backed Codex sign-in. There’s no model download, intermediary server, or separate API key. This is not an official OpenAI plugin, and OpenAI does not offer this private endpoint as a supported third-party API. It may stop working or be unavailable for your account. Use Apple Speech for offline recognition or OpenAI Compatible for a documented API.

## Set up from Discover

1. In **Settings → Plugins → Discover**, open **Codex Dictation** and click **Install Plugin**. If you already imported a copy from a file, remove it under **Installed** first, then install from Discover and reselect the new copy in your workflows.
2. On the installed plugin page, look for **Codex sign-in found**. If no compatible sign-in is found, set `cli_auth_credentials_store = "file"` in Codex’s `config.toml` (normally `~/.codex/config.toml`), then run `codex login` and sign in with ChatGPT. See [Codex sign-in and credential storage](https://developers.openai.com/codex/auth). Return to ExactWhisper to check again. Keychain-only and API-key sign-ins don’t work. ExactWhisper checks the file on this Mac; this does not verify server access or upload audio. If ChatGPT rejects the sign-in later, sign in again in Codex; the plugin never refreshes or changes credentials.
3. In **Workflows**, create or edit a shortcut, choose **Codex Dictation · ChatGPT (experimental)**, then click **Save Workflow**. The note beside Save explains that saving allows that shortcut to send recordings to ChatGPT. Installing the plugin does not send audio. To stop uploads, disable the shortcut, choose an offline engine, or turn off uploads in the workflow’s **More Options**.

If you use a custom `CODEX_HOME`, click **Change Sign-In Folder…** below the sign-in status and select the folder containing `auth.json`, not the file itself. **Use Default Folder** switches back to `~/.codex`. The app does not use your terminal’s `CODEX_HOME`; the standalone command-line check does. Never share the contents of `auth.json`.

## Build from source

Run `PluginRegistry/plugins/codex-dictation/build.sh` to build a local executable and manifest in `build/codex-dictation/`. To check the sign-in file without uploading anything, run `build/codex-dictation/codex-dictation --check-sign-in`. Import the manifest under **Settings → Plugins → Installed → Install from File…**. For a new local build, use a new output folder; don’t replace an installed executable in place.

Optional local artwork is not tracked or bundled with the plugin. Without it, the app uses the native terminal symbol.

## What leaves the Mac

After an approved workflow finishes recording, the plugin sends the WAV, authentication headers, and the workflow’s spoken language if set (for example, `en` for **English**). **Automatic / System** sends no language hint. The service may ignore the hint; it does not lock the output language. The plugin does not send a model, dictionary, transcript history, or refresh tokens. There is no streaming, translation, redirect following, or automatic retry by the plugin. It does not log audio, text, provider bodies, or secrets. Audio already sent cannot be recalled. ExactWhisper handles formatting, paste, and failure recovery separately. The plugin's cap is 20 MB per take and 64 KiB per response; the service may have other limits.

## API support

The [Sign in with ChatGPT preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) excludes transcription. The documented [OpenAI speech-to-text API](https://developers.openai.com/api/docs/guides/speech-to-text) is a separate product.
