#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/syllaroute-plugin-tests.XXXXXXXX")
fixture_pid=''
cleanup() {
    if [ -n "$fixture_pid" ]; then
        kill "$fixture_pid" 2>/dev/null || :
        wait "$fixture_pid" 2>/dev/null || :
    fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

xcrun swiftc -swift-version 6 -warnings-as-errors -o "$work/checks" \
    "$root"/Syllaroute/Plugins/CompatibleAPI.swift "$root"/Syllaroute/Plugins/PluginManifest.swift \
    "$root"/Syllaroute/Plugins/PluginSpeech.swift "$root"/Syllaroute/Plugins/SpeechRouteSupport.swift \
    "$root"/Tests/Plugins/*.swift
/usr/bin/python3 -I "$root/Examples/compatible-speech-fixture.py" >"$work/endpoint" &
fixture_pid=$!
count=0
until [ -s "$work/endpoint" ]; do
    kill -0 "$fixture_pid"
    count=$((count + 1))
    [ "$count" -lt 100 ] || exit 1
    sleep 0.05
done
IFS= read -r endpoint <"$work/endpoint"
SYLLAROUTE_TEST_SECRET=synthetic-only OPENAI_API_KEY=synthetic-only "$work/checks" "$root" "$endpoint"
