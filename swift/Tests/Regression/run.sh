#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
AUDIT="$(mktemp -d /tmp/dockswitcher-regression.XXXXXX)"
trap 'rm -rf "$AUDIT"' EXIT
mkdir -p "$AUDIT/Sources/DockCore" "$AUDIT/Sources/Regression"
cp "$ROOT"/Sources/DockCore/*.swift "$AUDIT/Sources/DockCore/"
cp "$ROOT/Tests/Regression/Regression.swift" "$AUDIT/Sources/Regression/"
python3 - "$ROOT" "$AUDIT" <<'PY'
import sys,pathlib
root,p=map(pathlib.Path,sys.argv[1:])
s=(root/"Sources/DockSwitcher/App.swift").read_text()
s=s[:s.index('@main struct DockSwitcherApp')]
(p/'Sources/Regression/Controller.swift').write_text(s)
(p/'Package.swift').write_text('''// swift-tools-version: 5.10
import PackageDescription
let package = Package(name:"Regression",platforms:[.macOS(.v13)],targets:[.target(name:"DockCore"),.executableTarget(name:"Regression",dependencies:["DockCore"])])
''')
PY
AUDIT_HELPER="${DOCK_SWITCHER_TEST_HELPER:-$ROOT/Vendor/dockutil-3.1.3/dockutil}" swift run -c release --package-path "$AUDIT" Regression
