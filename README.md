# ExactWhisper

A lightweight, shortcut-first macOS dictation app for Apple Silicon. Switch from on-device dictation to an engine you’ve configured by pressing a different shortcut.

**Requires an Apple Silicon Mac with macOS 26 or later.**

## Install ExactWhisper

**[Download for Mac](https://github.com/kazimshah39/exactwhisper/releases/download/v0.2.0-preview.2/ExactWhisper-0.2.0-preview.2-arm64.dmg)** · [Public preview](https://github.com/kazimshah39/exactwhisper/releases/tag/v0.2.0-preview.2)

Open the downloaded `.dmg`, drag **ExactWhisper** into **Applications**, then open it from there. The app is signed and notarized by Apple. No Xcode or Homebrew is needed.

### Try your first dictation

1. Open ExactWhisper and choose **Allow Microphone**. Paste at the cursor uses Accessibility and is optional. The default shortcut doesn’t need Input Monitoring.
2. In **Workflows**, follow the Apple Speech setup if prompted. macOS may need to download language files. You don’t need an account or a plugin.
3. Press **Option–Space**, say a short sentence, then press **Option–Space** again. Open **History** to see and copy what you said, even if paste at the cursor is off.

For Ghostty and other terminals that ExactWhisper recognizes, use **Paste Last Dictation** or copy from History. Automatic paste stays off there because ExactWhisper can’t verify which pane is active.

Closing Settings hides the Dock icon without stopping dictation. Reopen ExactWhisper from Applications or Spotlight to see Settings. Use **Quit ExactWhisper** to stop it.

## Features

- **Shortcuts for different workflows.** Keep multiple shortcuts active, each with its own engine, model, language, and text options. Press once to start and again to stop, or use Hold to Talk.
- **On-device and online dictation.** Use built-in Apple Speech, add Parakeet or Cohere Transcribe (Local), or configure an online engine. An online workflow or backup needs your approval before it can send audio.
- **Paste without replacing your clipboard.** Auto-paste inserts text at the intended cursor when it’s safe. Otherwise, use **Paste Last Dictation** or explicitly copy the result.
- **Dictation history.** Open **History** to copy or delete earlier dictations. ExactWhisper keeps the last 20 on this Mac for up to 7 days, even after you quit. Use the gear on that page to choose 1, 7, or 30 days. New entries show which engine and model transcribed them. No audio or sync.
- **Personal dictionary.** Correct misheard words on your Mac after transcription. Import or export FluidVoice-compatible replacement files.
- **Recover failed recordings.** Recovery is always on and keeps up to 20 failed recordings for 24 hours by default. Use its gear to change limits, retention, and the default engine for manual retries. Automatic backup engines are set separately in Workflows.

## Build from source

Developers need Xcode 26 and XcodeGen in addition to the Mac requirements above. No model downloads or third-party Swift packages are needed to build.

```sh
xcodegen generate
xcodebuild -project ExactWhisper.xcodeproj -scheme ExactWhisper \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/ExactWhisper.app
```

See the [app release guide](docs/app-release.md) for making a signed installer.

## Speech plugins

**Plugins → Discover** lists Parakeet, Cohere Transcribe (Local), OpenAI Compatible, and [Codex Dictation](PluginRegistry/plugins/codex-dictation/), an experimental plugin that uses a file-backed Codex sign-in. For local plugins, install the plugin and download a model from its **Installed** page before choosing it in a workflow. See the [speech connection examples](Examples/README.md) for manual setup and the [plugin guide](PluginRegistry/README.md) for contributions.

## Licensing

The project source is public. License terms for individual plugins and dependencies are documented with their source; the host has no open-source license.
