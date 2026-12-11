#!/bin/bash
# Command-line checks only. Never launch the app or depend on the live desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-checks} in
    checks)
        Tests/Dictionary/run.sh
        Tests/Plugins/run.sh
        Tests/Routing/run.sh
        work=$(mktemp -d "${TMPDIR:-/tmp}/exactwhisper-insertion.XXXXXXXX")
        trap 'rm -rf "$work"' EXIT
        xcrun swiftc -swift-version 6 -warnings-as-errors -o "$work/insertion" \
            ExactWhisper/System/{ClipboardPaste,InsertionTarget}.swift Tests/System/InsertionPolicyChecks.swift
        "$work/insertion"
        xcrun swiftc -swift-version 6 -warnings-as-errors -o "$work/clipboard" \
            ExactWhisper/System/{ClipboardPaste,InsertionTarget}.swift Tests/System/ClipboardPasteChecks.swift
        "$work/clipboard"
        xcrun swiftc -swift-version 6 -warnings-as-errors -o "$work/release-tail" \
            ExactWhisper/System/Microphone.swift Tests/System/RecordingReleaseTailChecks.swift
        "$work/release-tail"
        xcrun swiftc -swift-version 6 -warnings-as-errors -o "$work/dictation-history" \
            ExactWhisper/Core/DictationHistory.swift Tests/System/DictationHistoryChecks.swift
        "$work/dictation-history"
        ;;
    build)
        xcodegen generate
        exec nice -n 10 xcodebuild -quiet -project ExactWhisper.xcodeproj -scheme ExactWhisper \
            -configuration Debug -destination 'platform=macOS,arch=arm64' \
            -derivedDataPath build/Headless -jobs 2 CODE_SIGNING_ALLOWED=NO build
        ;;
    *) echo 'Usage: scripts/check-macos.sh [checks|build]' >&2; exit 2 ;;
esac
