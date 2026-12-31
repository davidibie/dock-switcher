#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
python3 - "$TMP/profiles.json" <<'PY'
import json
import pathlib
import sys
import uuid
root=pathlib.Path("/System/Applications")
candidates=[root / name for name in ("Notes.app","Calendar.app","Reminders.app","Mail.app","Messages.app","FaceTime.app","Music.app","Photos.app","Maps.app","Preview.app","Contacts.app","Calculator.app","Clock.app","App Store.app","TextEdit.app","Books.app","Dictionary.app","Weather.app","System Settings.app","Shortcuts.app")]
installed=[str(path) for path in candidates if path.is_dir()]
if len(installed)<3:
    raise SystemExit("Need at least three standard macOS applications for this fixture.")
profiles=[]
for size in (3,17,20):
    entries=installed[:size] + ["small-spacer"]*max(0,size-len(installed))
    profiles.append({"id":str(uuid.uuid4()),"name":f"Synthetic {size} items","apps":entries})
pathlib.Path(sys.argv[1]).write_text(json.dumps({"profiles":profiles,"spaceBindings":{},"autoSwitch":False}))
PY
DOCK_SWITCHER_TEST_HELPER="$PWD/Vendor/dockutil-3.1.3/dockutil" \
DOCK_SWITCHER_BENCHMARK_PROFILES="$TMP/profiles.json" \
swift run DockCoreChecks
