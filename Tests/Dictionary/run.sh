#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/syllaroute-dictionary.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
xcrun swiftc -swift-version 6 -warnings-as-errors -o "$work/checks" \
    "$root"/Syllaroute/Core/Contracts.swift "$root"/Syllaroute/Plugins/*.swift \
    "$root"/Syllaroute/Dictionary/*.swift "$root"/Tests/Dictionary/DictionaryChecks.swift
"$work/checks"
