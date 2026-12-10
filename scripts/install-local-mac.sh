#!/bin/bash
# Update the single daily copy only after an isolated QA build has passed.
# Never quits, opens, or sends input to the running app.
set -euo pipefail
if [[ ${EXACTWHISPER_DAILY_UPDATE:-} != 1 ]]; then
    echo 'Daily update is off. Run only in an agreed maintenance window. See docs/macos-testing.md.' >&2
    exit 1
fi
source_app=${1:?Usage: install-local-mac.sh PATH_TO_SIGNED_RELEASE_APP}
applications=${EXACTWHISPER_APPLICATIONS_DIR:-/Applications}
daily="$applications/ExactWhisper.app"
identifier=com.kazim.exactwhisper
# Historical bundle identifier, used only for the one-time upgrade.
legacy_identifier=$'com.kazim.\163\171\154\154\141\162\157\165\164\145'
# Keep backups outside the app profile: an empty new profile would block first-launch migration.
backup=${EXACTWHISPER_BACKUP_DIR:-"$HOME/Library/Application Support/$identifier.updates"}

bundle_id() { /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null; }
executable() { printf '%s/Contents/MacOS/%s' "$1" "$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$1/Contents/Info.plist")"; }
team() { codesign -dv --verbose=4 "$1" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2}'; }
fingerprint() { shasum -a 256 "$(executable "$1")" | awk '{print $1}'; }

# The current daily app: the renamed copy if present, otherwise exactly one pre-rename copy.
installed=()
for app in "$applications"/*.app; do
    [[ -d "$app" && ! -L "$app" ]] || continue
    case $(bundle_id "$app") in "$identifier"|"$legacy_identifier") installed+=("$app") ;; esac
done
[[ ${#installed[@]} -eq 1 ]] || { echo 'Expected exactly one installed daily copy. Nothing changed.' >&2; exit 1; }
current=${installed[0]}
current_bin=$(executable "$current")
running() { pgrep -fx "$current_bin" >/dev/null || pgrep -fx "$daily/Contents/MacOS/ExactWhisper" >/dev/null; }

[[ -d "$source_app" && "$source_app" != "$current" && "$source_app" != "$daily" ]]
[[ $(bundle_id "$source_app") = "$identifier" && $(executable "$source_app") = "$source_app/Contents/MacOS/ExactWhisper" ]]
codesign --verify --deep --strict "$source_app"
[[ -n $(team "$source_app") && $(team "$source_app") = "$(team "$current")" ]]
[[ $(lipo -archs "$source_app/Contents/MacOS/ExactWhisper") = arm64 ]]
if [[ "$current" != "$daily" && ( -e "$daily" || -L "$daily" ) ]]; then
    echo "$daily is already in use. Nothing changed." >&2; exit 1
fi
expected=$(fingerprint "$current")
release=$(fingerprint "$source_app")
if [[ "$current" = "$daily" && "$release" = "$expected" ]]; then echo 'Daily ExactWhisper is already up to date.'; exit 0; fi

umask 077
stage=$(mktemp -d "$applications/.exactwhisper-update.XXXXXX")
keep_stage=false
cleanup() { if ! $keep_stage; then rm -rf -- "$stage"; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ditto "$source_app" "$stage/ExactWhisper.app"
codesign --verify --deep --strict "$stage/ExactWhisper.app"
[[ $(fingerprint "$stage/ExactWhisper.app") = "$release" ]]

if running; then
    if [[ ${EXACTWHISPER_WAIT_FOR_QUIT:-} != 1 ]]; then
        echo 'The daily app is still running. Quit it before updating, or set EXACTWHISPER_WAIT_FOR_QUIT=1.' >&2; exit 1
    fi
    echo 'Signed ExactWhisper update staged; it installs after the running app quits.'
    while running; do sleep 1; done
fi
[[ $(fingerprint "$current") = "$expected" ]] || { echo 'Installed copy changed while waiting; update skipped.' >&2; exit 1; }

mkdir -p "$backup"
archive="$backup/previous-$(date +%Y%m%d-%H%M%S)-$$.zip"
ditto -c -k --keepParent "$current" "$archive"
rollback_check="$stage/rollback-check"
mkdir "$rollback_check"
ditto -x -k "$archive" "$rollback_check"
archived_app="$rollback_check/${current##*/}"
codesign --verify --deep --strict "$archived_app"
[[ $(bundle_id "$archived_app") = "$(bundle_id "$current")" && $(fingerprint "$archived_app") = "$expected" ]]
if running || [[ $(fingerprint "$current") != "$expected" ]]; then
    echo 'The daily app reopened or changed during backup. Update skipped.' >&2; exit 1
fi
# Keep the old bundle even if the install is interrupted during the swap.
keep_stage=true
mv "$current" "$stage/previous.app"
if mv "$stage/ExactWhisper.app" "$daily" && codesign --verify --deep --strict "$daily" &&
    [[ $(fingerprint "$daily") = "$release" ]]; then
    keep_stage=false
    echo "Updated $daily without opening it. Rollback archive: $archive"
    exit 0
fi
echo 'Update verification failed; restoring the previous app.' >&2
if ! running; then
    if [[ -d "$daily" ]]; then mv "$daily" "$stage/failed.app"; fi
    mv "$stage/previous.app" "$current"
    keep_stage=false
else
    echo "Previous copy preserved at $stage/previous.app. Quit the app before restoring it." >&2
fi
exit 1
