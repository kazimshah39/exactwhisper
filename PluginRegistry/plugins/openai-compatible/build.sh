#!/bin/bash
# Build and check the standalone connector without signing or publishing it.
set -euo pipefail
[[ $# == 1 && ! -e "$1" && ! -L "$1" ]] || { echo 'Usage: bash build.sh /path/to/new/executable' >&2; exit 2; }
output=$1
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
xcrun swiftc -swift-version 6 -warnings-as-errors -O -target arm64-apple-macos26.0 \
    -o "$output" "$here/OpenAICompatiblePlugin.swift" \
    "$root/ExactWhisper/Plugins/CompatibleAPI.swift" "$root/ExactWhisper/Plugins/SpeechRouteSupport.swift"
/usr/bin/python3 -I "$here/check.py" "$output"
