# Syllaroute

A lightweight, shortcut-first macOS dictation app for Apple Silicon. The name combines **syllable** and **route**: each shortcut chooses where its recording goes. Switch from an offline model to an API engine just by pressing a different shortcut.

**Status:** Working first-release development build for Apple Silicon and macOS 26+. See the [native verification notes](docs/verification.md) for what was tested. The app is not published.

## Run locally

Requires an Apple Silicon Mac with macOS 26 or later, Xcode 26, and XcodeGen. No model downloads or third-party Swift packages are needed for this build.

```sh
xcodegen generate
xcodebuild -project Syllaroute.xcodeproj -scheme Syllaroute \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/Syllaroute.app
```

Opening Syllaroute shows Settings and its Dock icon. Closing Settings hides the icon without stopping dictation. Open the app again from Finder or Spotlight to get the same Settings window. Use **Quit Syllaroute** to stop the app. Syllaroute has no menu-bar status icon.

1. In **Get Started**, allow Microphone access to record and Accessibility access if you want to paste at the cursor. Modifier-only shortcuts can need Input Monitoring; you can review permissions under **General → Review Permissions**.
2. In **Engines**, see built-in Apple Speech and added engines. Try **Apple Speech · Standard** for English or French, or **Extended Languages** for Turkish and local term hints. Apple Speech language files are managed by macOS. For Parakeet or Cohere Transcribe (Local), install the plugin, then download its model under **Plugins → Installed**. **Ready offline** means the model is ready on this Mac. An existing Whisper workflow can still use its cached model, but no new Whisper downloads are offered.
3. In **Workflows**, choose **New Workflow** to set its engine, language, and **Shortcut**. If the primary model needs setup, follow the action in the editor or choose **Save Disabled** to finish later. Press the shortcut once to start and again to stop, or choose **Hold to Talk**. Press **Escape** to cancel and dismiss the indicator without a message. Turn this off under **General → Dictation controls**. You can bind a combination or a single key macOS delivers to the app. If auto-paste is off or the original field is no longer safe, the result stays in memory without a popup. Use the separate **Paste Last Dictation** shortcut or copy from Settings.
4. Use **Plugins → Discover** to browse reviewed speech plugins, or **Installed → Install from File…** to review a trusted manifest. OpenAI Compatible supports multiple named servers and transcription models. Older custom connections keep working and can be moved after installing the plugin. In **Dictionary**, preview and enable optional term packs for Apple Speech Extended Languages.

See [speech connection examples](Examples/README.md) for manual plugin setup and [speech model QA](Tests/Speech/README.md) for the comparison.

## Community plugins

See the [contributor and release guide](PluginRegistry/README.md) for source submissions, local manual testing, and maintainer-signed releases. Discover installs the three official plugins from the [public catalog](https://raw.githubusercontent.com/kazimshah39/syllaroute/main/PluginRegistry/catalog-v1.json). Their signed, Apple-notarized executables are listed under [GitHub Releases](https://github.com/kazimshah39/syllaroute/releases). Manual manifest import is also available. The host app itself is not published as a download.

## First working milestone

[Project rules and memory](AGENTS.md) require source research, a written plan, and explicit user approval before building features.

1. **Two live shortcuts.** One offline, one using a separately installed sample executable. Each locks the engine, model, language, format, and insertion target at the start. Capture one recording at a time. Never switch providers unless the shortcut explicitly allows it. Never press Return. If the original target is no longer safe, silently keep the result for Paste Last Dictation or explicit Copy. Make auto-paste configurable and preserve the clipboard.
2. **Local speech first.** Start with Apple’s on-device speech. Offer additional on-device models through optional plugins. Measure shortcut-to-capture and release-to-insertion separately from model-only timing.
3. **One kind of plugin.** A user-approved manifest and executable exchange one temporary WAV and versioned JSON for one transcript. No shell invocation, no inherited credentials, and no clipboard or dictionary passed by the host by default. A separate process is not a sandbox. Prove the contract with a fixed reply before connecting a real API. Any experimental Codex connector is separate and opt-in.
4. **One dictionary.** Save the desired spelling and optional misheard forms under **My Words**; add or approve a correction through **Correct Last Dictation**. Back up and restore **My Words** as readable JSON. **Term Packs** can also be imported and shared as Syllaroute JSON. Preview before enabling. No importers for other apps. Personal rules win; show pack conflicts rather than silently choosing. Test raw and corrected text through either shortcut in **Say & Test**. Apply replacements locally; remote vocabulary hints require explicit opt-in.

Each shortcut can optionally choose one configured local or remote engine/model as its fallback. Remote fallback requires explicit permission for that shortcut and destination. Without a usable backup, failed recordings can be retried from a short-lived local Recovery list. No background edit watching, persistent transcripts, or silent cloud fallback. See the milestone in [the project brief](docs/first-milestone.md).

## Licensing

The project source is public. License terms for individual plugins and dependencies are documented with their source; the host has no open-source license.
