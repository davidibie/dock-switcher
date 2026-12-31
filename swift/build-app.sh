#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "${UNIVERSAL_BUILD:-0}" == "1" ]]; then
    swift build -c release --arch arm64 --arch x86_64
    BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/DockSwitcher"
else
    swift build -c release
    BIN="$(swift build -c release --show-bin-path)/DockSwitcher"
fi
VERSION="$(cat VERSION)"
BUILD_NUMBER="$(cat BUILD_NUMBER)"
mkdir -p dist
BUILD_STAGE="$(mktemp -d "$PWD/dist/.build-app.XXXXXX")"
trap 'rm -rf "$BUILD_STAGE"' EXIT
APP="$BUILD_STAGE/Dock Switcher Swift.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers" "$APP/Contents/Resources/ThirdParty"
cp "$BIN" "$APP/Contents/MacOS/DockSwitcher"
cp Vendor/dockutil-3.1.3/dockutil "$APP/Contents/Helpers/dockutil"
chmod 755 "$APP/Contents/Helpers/dockutil"
cp Vendor/dockutil-3.1.3/*.txt "$APP/Contents/Resources/ThirdParty/"
cp README.md BENCHMARKS.md CHANGELOG.md TESTING.md KNOWN-ISSUES.md "$APP/Contents/Resources/"
codesign --verify --strict "$APP/Contents/Helpers/dockutil"
# Multi-resolution native application icon generated from the original logo.
ICONSET="$(mktemp -d)/DockSwitcher.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size*2))
    sips -z "$double" "$double" icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/DockSwitcher.icns"
rm -rf "$(dirname "$ICONSET")"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Dock Switcher Swift</string>
<key>CFBundleDisplayName</key><string>Dock Switcher Swift</string>
<key>CFBundleIdentifier</key><string>local.dockswitcher.swift</string>
<key>CFBundleExecutable</key><string>DockSwitcher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>CFBundleIconFile</key><string>DockSwitcher</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
DEST="$PWD/dist/Dock Switcher Swift.app"
if [[ -e "$DEST" ]]; then mv "$DEST" "$BUILD_STAGE/previous.app"; fi
if ! mv "$APP" "$DEST"; then
    if [[ -e "$BUILD_STAGE/previous.app" ]]; then mv "$BUILD_STAGE/previous.app" "$DEST"; fi
    exit 1
fi
printf 'Built %s\n' "$DEST"
