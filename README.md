# ExactWhisper

A lightweight, shortcut-first macOS dictation app for Apple Silicon. Switch from on-device dictation to an engine you’ve configured by pressing a different shortcut.

**Status:** Working first-release development build for Apple Silicon and macOS 26+. See the [native verification notes](docs/verification.md) for what was tested. The app is not published.

## Run locally

Requires an Apple Silicon Mac with macOS 26 or later, Xcode 26, and XcodeGen. No model downloads, third-party Swift packages, or reference checkouts are needed for this build.

```sh
xcodegen generate
xcodebuild -project ExactWhisper.xcodeproj -scheme ExactWhisper \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Debug/ExactWhisper.app
```

Opening ExactWhisper shows Settings and its Dock icon. Closing Settings hides the icon without stopping dictation. Open the app again from Finder or Spotlight to get the same Settings window. Use **Quit ExactWhisper** to stop the app. ExactWhisper has no menu-bar status icon.

1. Allow microphone access to record. In **General → Permissions**, you can also enable paste at the cursor or grant Input Monitoring if your shortcut needs it.
2. In **Engines**, see built-in Apple Speech and added engines. Try **Apple Speech · Standard** for English or French, or **Extended Languages** for Turkish and other supported languages. Apple Speech language files are managed by macOS. For Parakeet or Cohere Transcribe (Local), install the plugin, then download the model you want under **Plugins → Installed**. With the multi-model Cohere release, Nano (the smaller recommended choice) and full-size Transcribe 2 can be downloaded side by side. Each workflow chooses its own model. If an older Cohere plugin only shows Nano, open its card in **Discover** or **Installed** and press **Update Plugin**. Updating keeps your workflows and downloaded models. **Ready offline** means the model is ready on this Mac. An existing Whisper workflow can still use its cached model, but no new Whisper downloads are offered.
3. In **Workflows**, choose **New Workflow**, pick a shortcut and engine, then save. For a new online engine, a note beside **Save Workflow** shows where saving lets the shortcut send recordings. Press the shortcut once to start and again to stop; press **Escape** to cancel. For **Hold to Talk**, backup engines, and text options, open **More Options**. If ExactWhisper can’t safely paste, use **Paste Last Dictation** or copy from Settings.
4. Use **Plugins → Discover** to browse reviewed speech plugins, or **Installed → Install from File…** to review a trusted manifest. OpenAI Compatible supports multiple named servers and transcription models. Older custom connections keep working and can be moved after installing the plugin. In **Dictionary → Add Word**, enter the wrong word and the correct word. Use **… → Import…** to load replacements from a FluidVoice dictionary JSON.

See [speech connection examples](Examples/README.md) for manual plugin setup, [speech model QA](Tests/Speech/README.md) for the comparison, and [quiet macOS testing](docs/macos-testing.md) for checks that leave the working desktop alone.

### Moving from an earlier build

Quit the earlier app before opening ExactWhisper. On first launch, ExactWhisper copies your workflows, dictionary, managed plugins, model files, and unexpired Recovery recordings into its own profile. It leaves the original profile intact and does not broaden any permission to upload audio. If a copy fails, fix the storage issue and reopen ExactWhisper to retry. An existing ExactWhisper profile is never replaced.

macOS treats ExactWhisper as a new app. Grant Microphone access when asked, and review Accessibility and Input Monitoring under **General → Permissions** if you use paste or global shortcuts. If an API key cannot be copied quietly from Keychain, find the affected connection under **Plugins → Installed**, edit it, and enter the key again. Manually installed plugins still use the executable you selected; keep it in place or review a fresh manifest if you move it.

## Community plugins

See the [contributor and release guide](PluginRegistry/README.md) for source submissions, local manual testing, and maintainer-signed releases. Discover uses the configured [ExactWhisper catalog](https://raw.githubusercontent.com/kazimshah39/exactwhisper/main/PluginRegistry/catalog-v1.json) and [GitHub Releases](https://github.com/kazimshah39/exactwhisper/releases) for the three official plugins. Manual manifest import is also available. [Codex Dictation](PluginRegistry/plugins/codex-dictation/) is a separate experimental, manual-install plugin that uses a file-backed ChatGPT sign-in; it is not in the catalog. The host app itself is not published as a download.

## First working milestone

[Project rules and memory](AGENTS.md) call for focused research and a short plan before implementing requested changes.

1. **Two live shortcuts.** One offline, one using a separately installed sample executable. Each locks the engine, model, language, format, and starting window at the start. If no editor was focused, you can focus one in the same window and document before you stop. Capture one recording at a time. Never switch providers unless the shortcut explicitly allows it. Never press Return. If the target is no longer safe, silently keep the result for Paste Last Dictation or explicit Copy. Make auto-paste configurable and preserve the clipboard.
2. **Local speech first.** Start with Apple’s on-device speech. Offer additional on-device models through optional plugins. Measure shortcut-to-capture and release-to-insertion separately from model-only timing.
3. **One kind of plugin.** A user-approved manifest and executable exchange one temporary WAV and versioned JSON for one transcript. No shell invocation, no inherited credentials, and no clipboard or dictionary passed by the host by default. A separate process is not a sandbox. Prove the contract with a fixed reply before connecting a real API. Any experimental Codex connector is separate and opt-in.
4. **One dictionary.** Save a wrong word and its correction. Apply replacements locally after transcription, regardless of engine. Import and export personal replacements as FluidVoice-compatible JSON.

Each shortcut can optionally choose one configured local or remote engine/model as its fallback. Remote fallback requires explicit permission for that shortcut and destination. Without a usable backup, failed recordings can be retried from a short-lived local Recovery list. No background edit watching, persistent transcripts, or silent cloud fallback. See the milestone in [the project brief](docs/first-milestone.md).

## Design references

Optional local checkouts and pinned source snapshots sit in the Git-ignored `references/` directory. They are not build inputs or vendored source.

| Reference | What it informed |
| --- | --- |
| [Voce v0.4.25](https://github.com/sgstq/voce/blob/v0.4.25/Voce/Core/Config/DictationProfile.swift) | Keep several shortcut profiles active and share provider configuration. No license detected; design reference only. |
| [VoicePort v0.3.29](https://github.com/forwaryan/voiceport/blob/v0.3.29/docs/TRANSCRIPTION_PLUGINS.md) | Separate executable plugin definitions from configured connections. One request per process. MIT. |
| [FluidVoice v1.6.13](https://github.com/altic-dev/FluidVoice/blob/v1.6.13/Sources/Fluid/UI/DictionaryWordWizard.swift) | Start from the wanted spelling, review misheard forms, and test before relying on a correction. Its [readable JSON export](https://github.com/altic-dev/FluidVoice/blob/v1.6.13/Sources/Fluid/Services/DictionaryTransferService.swift) is the compatibility reference for personal dictionary JSON. GPL-3.0. |
| [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift/tree/9f99b5c) | Candidate for downloadable, on-device multilingual speech. MIT; not linked yet. |

| [Speecher v0.3.0](https://github.com/firemonster612/speecher/tree/v0.3.0) (`7fa7b509`) | Has a real app-wide speech fallback list and provider-switching tests. Read `references/speecher/` for selected settings, routing code, and tests. MIT. |
| [NanoDictate v0.1.46](https://github.com/kodmial/nanodictate/tree/v0.1.46) (`bf4fabd4`) | Has a global failover order and tests for attempts that can overlap. Read `references/nanodictate/` for selected config, docs, and tests. MIT. ExactWhisper will not send recordings to multiple providers at once. |

No reference runtime code or pack content was copied into the app. User-supplied local-only icons are not tracked. The project source is public. License terms for individual plugins and dependencies are documented with their source; the host has no open-source license.
