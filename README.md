# ExactWhisper

A lightweight, shortcut-first macOS dictation app for Apple Silicon. Switch from on-device dictation to an engine you’ve configured by pressing a different shortcut.

The app is available to build from source. There’s no app download; published speech plugins can be installed from inside ExactWhisper.

## Features

- **Shortcuts for different workflows.** Keep multiple shortcuts active, each with its own engine, model, language, and text options. Press once to start and again to stop, or use Hold to Talk.
- **On-device and online dictation.** Use built-in Apple Speech, add Parakeet or Cohere Transcribe (Local), or configure an online engine. An online workflow or backup needs your approval before it can send audio.
- **Paste without replacing your clipboard.** Auto-paste inserts text at the intended cursor when it’s safe. Otherwise, use **Paste Last Dictation** or explicitly copy the result.
- **Dictation history.** Open **History** to copy or delete earlier dictations. ExactWhisper keeps the last 20 on this Mac for up to 7 days, even after you quit. Use the gear on that page to choose 1, 7, or 30 days. New entries show which engine and model transcribed them. No audio or sync.
- **Personal dictionary.** Correct misheard words on your Mac after transcription. Import or export FluidVoice-compatible replacement files.
- **Recover failed recordings.** Recovery is always on and keeps up to 20 failed recordings for 24 hours by default. Use its gear to change limits, retention, and the default engine for manual retries. Automatic backup engines are set separately in Workflows.

## Run locally

Requires an Apple Silicon Mac with macOS 26 or later, Xcode 26, and XcodeGen. No model downloads or third-party Swift packages are needed for this build.

```sh
xcodegen generate
xcodebuild -project ExactWhisper.xcodeproj -scheme ExactWhisper \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/ExactWhisper.app
```

Opening ExactWhisper shows Settings and its Dock icon. Closing Settings hides the icon without stopping dictation. Open the app again from Finder or Spotlight to get the same Settings window. Use **Quit ExactWhisper** to stop the app. ExactWhisper has no menu-bar status icon.

1. Allow microphone access to record. In **General → Permissions**, you can also enable paste at the cursor or grant Input Monitoring if your shortcut needs it.
2. In **Workflows → New Workflow**, pick a shortcut, model, and language. The Engine menu shows only ready choices. Use **Set Up Apple Speech…** to prepare **Standard** for English or French, or **Extended Languages** for Turkish and other supported languages. **Ready offline** means it’s ready on this Mac. macOS manages those files. **Plugins → Installed → Apple Speech** lets you check readiness, set up languages, or release a language reservation.
3. Use **Get More Models…** to open Plugins without losing your edits. For Parakeet or Cohere Transcribe (Local), install the plugin and download the model on its **Installed** page. Each workflow picks its own model. For a new online engine, a note beside **Save Workflow** shows where saving lets the shortcut send recordings. Press the shortcut once to start and again to stop; press **Escape** to cancel. For **Hold to Talk**, backup engines, and text options, open **More Options**. If ExactWhisper can’t safely paste, use **Paste Last Dictation** or copy from Settings.
4. Use **Plugins → Discover** to browse reviewed speech plugins, or **Installed → Install from File…** to review a trusted manifest. To update an official plugin, open its page and press **Update Plugin**. This keeps your workflows and downloads. OpenAI Compatible supports multiple named servers and transcription models. Older custom connections keep working and can be moved after installing the plugin. In **Dictionary → Add Word**, enter the wrong word and the correct word. Use **… → Import…** to load replacements from a FluidVoice dictionary JSON.

See the [speech connection examples](Examples/README.md) for manual plugin setup.

### Moving from an earlier build

Quit the earlier app before opening ExactWhisper. On first launch, ExactWhisper copies your workflows, dictionary, managed plugins, model files, and unexpired Recovery recordings into its own profile. It leaves the original profile intact and does not broaden any permission to upload audio. If a copy fails, fix the storage issue and reopen ExactWhisper to retry. An existing ExactWhisper profile is never replaced.

macOS treats ExactWhisper as a new app. Grant Microphone access when asked, and review Accessibility and Input Monitoring under **General → Permissions** if you use paste or global shortcuts. If an API key cannot be copied quietly from Keychain, find the affected connection under **Plugins → Installed**, edit it, and enter the key again. Manually installed plugins still use the executable you selected; keep it in place or review a fresh manifest if you move it.

## Speech plugins

**Plugins → Discover** lists Parakeet, Cohere Transcribe (Local), OpenAI Compatible, and [Codex Dictation](PluginRegistry/plugins/codex-dictation/), an experimental plugin that uses a file-backed Codex sign-in. Published plugins are available on [GitHub Releases](https://github.com/kazimshah39/exactwhisper/releases). See the [plugin guide](PluginRegistry/README.md) for manual setup and contributions.

## Licensing

The project source is public. License terms for individual plugins and dependencies are documented with their source; the host has no open-source license.
