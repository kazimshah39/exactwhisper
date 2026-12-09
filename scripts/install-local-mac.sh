#!/bin/bash
# Update the single daily copy only after an isolated QA build has passed.
set -euo pipefail
source_app=${1:?Usage: install-local-mac.sh PATH_TO_SIGNED_RELEASE_APP}
daily=/Applications/Syllaroute.app
identifier=com.kazim.syllaroute
backup="$HOME/Library/Application Support/$identifier/update-backups"
helper="$(cd "$(dirname "$0")" && pwd)/../build/qa/native"

bundle_id() { /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$1/Contents/Info.plist"; }
team() { codesign -dv --verbose=4 "$1" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2}'; }
[[ -d "$source_app" && "$source_app" != "$daily" && ! -L "$daily" ]]
[[ $(bundle_id "$source_app") = "$identifier" ]]
codesign --verify --deep --strict "$source_app"
[[ -d "$daily" && $(bundle_id "$daily") = "$identifier" ]]
[[ -n $(team "$source_app") && $(team "$source_app") = "$(team "$daily")" ]]
[[ -x "$helper" ]] || { echo 'Build the native QA helper before updating the daily app.' >&2; exit 1; }

stage=$(mktemp -d /Applications/.syllaroute-update.XXXXXX)
keep_stage=false
cleanup() { if ! $keep_stage; then rm -rf -- "$stage"; fi; }
trap cleanup EXIT
ditto "$source_app" "$stage/Syllaroute.app"
codesign --verify --deep --strict "$stage/Syllaroute.app"

running() { pgrep -f '^/Applications/Syllaroute.app/Contents/MacOS/Syllaroute$' >/dev/null; }
if running; then
    # Refuse to quit if dictation, transcription, or an open setup sheet could be in progress.
    # Read only this app's accessibility tree; do not test against the user profile.
    tree=$("$helper" dump "$identifier" 6)
    if grep -Eq 'Syllaroute Dictation|AXSheet' <<< "$tree"; then
        echo 'Daily Syllaroute has active work. The installed copy was left unchanged.' >&2; exit 1
    fi
    osascript -e 'tell application id "com.kazim.syllaroute" to quit'
    for i in {1..40}; do if ! running; then break; fi; sleep 0.25; done
    if running; then echo 'Daily Syllaroute did not quit cleanly; update skipped.' >&2; exit 1; fi
fi

umask 077
mkdir -p "$backup"
archive="$backup/Syllaroute-$(date +%Y%m%d-%H%M%S)-$$.zip"
ditto -c -k --keepParent "$daily" "$archive"
unzip -tq "$archive"
mv "$daily" "$stage/previous.app"
restore() {
    echo 'Update verification failed; restoring the previous app.' >&2
    if running; then
        osascript -e 'tell application id "com.kazim.syllaroute" to quit' || true
        for i in {1..40}; do if ! running; then break; fi; sleep 0.25; done
    fi
    if running; then
        keep_stage=true
        echo "Updated process did not quit. Previous copy preserved at $stage/previous.app." >&2
        return 1
    fi
    if [[ -d "$daily" ]]; then mv "$daily" "$stage/failed.app"; fi
    mv "$stage/previous.app" "$daily"
    open "$daily"
}
if ! mv "$stage/Syllaroute.app" "$daily" || ! codesign --verify --deep --strict "$daily" || ! open "$daily"; then
    restore; exit 1
fi
for i in {1..40}; do
    if running && "$helper" windows "$identifier" 2>/dev/null | grep -Fxq 'Syllaroute Settings'; then
        echo "Updated $daily. Previous app: $archive"
        exit 0
    fi
    sleep 0.25
done
restore
exit 1
