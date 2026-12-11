#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
out=${1:-"$root/build/codex-dictation"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
# Never replace the executable of an installed manual plugin in place.
if [[ -e "$out/codex-dictation" || -e "$out/manifest.json" ]]; then
  printf 'Choose a new, empty output folder: %s\n' "$out" >&2
  exit 1
fi
xcrun swiftc -target arm64-apple-macos26.0 -swift-version 6 -warnings-as-errors -O \
  "$root/ExactWhisper/Plugins/SpeechRouteSupport.swift" "$root/ExactWhisper/Plugins/CodexSignIn.swift" \
  "$here/CodexDictation.swift" "$here/PluginRequest.swift" "$here/Entry.swift" -o "$out/codex-dictation"
# Local-only executable; it is not a catalog package or notarized release.
codesign --force --sign - "$out/codex-dictation"
codesign --verify --strict "$out/codex-dictation"
python3 - "$out" <<'PY'
import json
import sys
from pathlib import Path
out = Path(sys.argv[1])
(out / 'manifest.json').write_text(json.dumps({
    'version': 1,
    'id': '9244db49-9758-46b6-a952-c46d0fb30b7c',
    'name': 'Codex Dictation',
    'executable': str(out / 'codex-dictation'),
    'destination': 'https://chatgpt.com/backend-api/transcribe',
    'models': ['codex-dictation'],
}, indent=2) + '\n')
PY
printf 'Import this manifest in Settings → Plugins → Installed: %s/manifest.json\n' "$out"
