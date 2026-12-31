#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="$PWD/dist/Dock Switcher Swift.app"
VERSION="$(cat VERSION)"
NAME="Dock-Switcher-Swift-${VERSION}-universal"
codesign --verify --deep --strict "$APP"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Documentation"
ditto "$APP" "$STAGE/Dock Switcher Swift.app"
cp "Start Here.html" "$STAGE/"
cp README.md CHANGELOG.md BENCHMARKS.md TESTING.md KNOWN-ISSUES.md "$STAGE/Documentation/"
cp -R "$APP/Contents/Resources/ThirdParty" "$STAGE/Documentation/ThirdParty"
ZIP="$PWD/dist/$NAME.zip"
ditto -c -k --sequesterRsrc "$STAGE" "$ZIP"
unzip -tq "$ZIP"
(cd dist && shasum -a 256 "$NAME.zip" > "$NAME.zip.sha256")
ln -s /Applications "$STAGE/Applications"
DMG="$PWD/dist/$NAME.dmg"
hdiutil create -ov -volname "Dock Switcher" -srcfolder "$STAGE" -format UDZO "$DMG"
hdiutil verify "$DMG"
(cd dist && shasum -a 256 "$NAME.dmg" > "$NAME.dmg.sha256")
echo "Beta download: $ZIP and $DMG"
