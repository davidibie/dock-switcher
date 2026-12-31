#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
UNIVERSAL_BUILD=1 ./build-app.sh
APP="$PWD/dist/Dock Switcher Swift.app"
# External dependency is distributed intact; integration test uses the exact bundled binary.
DOCK_SWITCHER_TEST_HELPER="$APP/Contents/Helpers/dockutil" \
  "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/DockCoreChecks"
DOCK_SWITCHER_TEST_HELPER="$APP/Contents/Helpers/dockutil" Tests/Regression/run.sh
codesign --verify --deep --strict "$APP"
for binary in "$APP/Contents/MacOS/DockSwitcher" "$APP/Contents/Helpers/dockutil"; do
    archs="$(lipo -archs "$binary")"
    [[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || { echo "Missing universal architecture"; exit 1; }
done
./package-beta.sh
