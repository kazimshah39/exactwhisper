# Test Mac apps without interrupting work

**Default: the working desktop is not a test environment.** Never run foreground QA against it or restart the daily app during active work. A separate app ID protects files, not the desktop: TextEdit activation, synthetic keys/clicks, the general clipboard, microphone, screenshots, and system appearance still affect that macOS login session. Minimized windows, a separate Terminal, or a separate Space do not fix that. Do not sample idle time and assume that means permission.

## Choose the lightest test that proves the change

| Where | Run here | Does not prove |
| --- | --- | --- |
| **Command line** (`scripts/check-macos.sh`) | Dictionary rules, plugin protocol, loopback HTTP, and validation in temp files. Use `scripts/check-macos.sh build` for an unsigned compile-only build with two build jobs, no launch. Prefer hosted CI when even local CPU use matters. | What a window looks like, actual keyboard input or paste, microphone and macOS permission prompts. |
| **GitHub Actions, Apple Silicon** (`macos-26`) | Routine pull-request compile and repeatable tests with fictional data and no signing secrets. Save logs and use result bundles if adding XCTest targets. | Real audio devices, a persistent logged-in test desktop, or the daily install. Don't rely on these unless separately demonstrated. |
| **Dedicated test Mac** (recommended for full QA) | A spare Apple Silicon Mac or a hosted bare-metal Mac with a dedicated logged-in QA user. Use separate signed app ID, files and credentials. Run the automation on that Mac, not on the development desktop. A private remote shell can dispatch checks; Screen Sharing is only for setup or diagnosis, not how automated input is sent. | A hosted Mac without an input device can't prove the real-mic path. Check physical keyboard, microphone, OS permissions, sleep/wake and audio devices on a physical QA Mac with those devices. |
| **macOS VM, optional** | A guest desktop isolates focus, clipboard and system settings on an Apple Silicon host. Run all GUI input inside the guest via SSH into a logged-in QA session; avoid opening a guest window on the host during work. Good for repeatable clean installs, permission prompts and layout. | No free isolation from CPU/RAM/disk use. Guest audio, hardware hotkeys, Apple Speech assets and graphics need specific validation. No VM, image download, or account setup by default. |

A spare Mac is a better investment than a local VM if you need frequent full-system checks across several apps. Start with the first two rows: no extra hardware is necessary for most changes. Don't buy or rent anything just to run logic tests. A standard hosted runner and a Mac with a persistent QA desktop serve different jobs.

## ExactWhisper workflow

1. **Develop:** keep recording, shortcut routing, upload approval, Recovery rules, and insertion decisions testable using fake inputs and a temporary profile. Recorded WAV fixtures and a loopback or in-process transport prove app wiring without live speech, a private provider session, or real recordings. Keep those checks separate from physical hardware tests.
2. **Review UI selectively:** use the existing `scripts/qa/` native tests on a dedicated desktop. Keep stable accessibility IDs and use window-only screenshots. XCTest/XCUIAutomation is useful for a maintained suite of visible controls but doesn't make foreground tests safe on a working login. Rendering a SwiftUI view alone is not proof the complete flow works. Approvals, focus changes, global shortcuts, clipboard, and real audio get separate, narrowly scoped acceptance checks.
3. **Release separately:** stage an app copy; do not quit, replace or relaunch `/Applications/ExactWhisper.app` as a side effect of testing. Only update in an agreed maintenance window with a known rollback. Keep that operation separate from CI and UI QA. Report what was tested and what wasn't.

On a dedicated QA desktop or in an agreed window, set `EXACTWHISPER_DESKTOP_QA=1` for the individual foreground command, rebuild `scripts/qa/NativeQA.swift` before use, and follow the fixture requirements in the specific QA script. Do not export the opt-in in a shell profile or general CI configuration. The daily installer separately requires `EXACTWHISPER_DAILY_UPDATE=1`. Use `EXACTWHISPER_WAIT_FOR_QUIT=1` to stage the update while the app is running and install after the user quits. The installer verifies the signature and binary on disk and keeps a rollback archive. It does not quit or reopen the app. These are deliberate opt-ins, not isolation or a substitute for checking the target Mac. Do not run older unguarded helpers from `build/` on the active desktop.

## Paste delivery acceptance

On an isolated QA desktop with Accessibility and event-posting access, compile and run the native insertion fixture. It opens a temporary Chrome profile and a local `contenteditable` editor. It starts without a focused editor, focuses one before stop, then requires one real browser paste event per insertion, the expected text at the caret, no Enter, clipboard restoration, and rejection after switching from a pinned editor or changing tabs after stop.

```sh
xcrun swiftc -swift-version 6 -warnings-as-errors -o /tmp/exactwhisper-native-insertion \
  ExactWhisper/System/{ClipboardPaste,InsertionTarget}.swift Tests/System/NativeInsertionChecks.swift
EXACTWHISPER_DESKTOP_QA=1 /tmp/exactwhisper-native-insertion --desktop --browser
```

Repeat with `--zed` for a disposable Zed document, or omit `--browser`/`--zed` for TextEdit and Ghostty. The fixture checks insertion, not the full shortcut/recording path. For release acceptance, use a QA build/profile with fixed reply audio and both real shortcuts; on a disposable ChatGPT draft, test both starting with the composer focused and clicking it while recording. Verify text appears at the caret or replaces the selected text, clear the draft manually, and never send it. Compare with TypeWhisper on the same editor if either delivery path differs. Also verify that switching apps while processing leaves the result available for Paste Last and does not paste anywhere.

## Sources checked

- [Apple: adding tests to your Xcode project](https://developer.apple.com/documentation/xcode/adding-tests-to-your-xcode-project) (direct code tests with stubs versus real UI interaction), and [Xcode Cloud actions](https://developer.apple.com/documentation/xcode/configuring-your-xcode-cloud-workflow-s-actions) (build/test separation, artifacts and temporary build environments). Xcode Cloud is an alternative if already configured; ExactWhisper doesn't need App Store Connect to get the GitHub checks running.
- [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) (ARM64 `macos-26`, fresh job machines, resource and virtualization limits).
- [Apple: macOS guests on Apple Silicon](https://developer.apple.com/documentation/virtualization/running-macos-in-a-virtual-machine-on-apple-silicon), [Tart: accessing a guest](https://tart.run/quick-start/#ssh-access), and [Apple: resetting protected resources](https://developer.apple.com/documentation/xcode/resetting-access-to-protected-resources-in-macos). Do not reset the working Mac's TCC permissions to test onboarding.
- [TypeWhisper CI](https://github.com/TypeWhisper/typewhisper-mac/blob/8ab179c028ab384359bddcdc24b31cc159e1a870/.github/workflows/build.yml) and its [Recovery tests](https://github.com/TypeWhisper/typewhisper-mac/blob/8ab179c028ab384359bddcdc24b31cc159e1a870/TypeWhisperTests/DictationRecoveryAudioStoreTests.swift) were inspected in the local pinned checkout. They show separate build/test jobs and a temporary-directory audio-store test with synthetic samples and no foreground input. This is a reference, not a dependency or source copy.
