#!/bin/bash
# Builds a release binary and wraps it in build/HPCBar.app.
# A real bundle is needed for notifications and to hide the Dock icon.
set -euo pipefail
cd "$(dirname "$0")/.."

# Release builds pass the version, e.g. VERSION=0.3.0 BUILD=3 ./Scripts/bundle.sh
VERSION="${VERSION:-0.2.0}"
BUILD="${BUILD:-2}"

swift build -c release
APP=build/HPCBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
BIN="$(swift build -c release --show-bin-path)"
cp "$BIN/HPCBar" "$APP/Contents/MacOS/HPCBar"
# The command-line tool. Not in MacOS/, where "hpcbar" and "HPCBar" would be the same file.
cp "$BIN/HPCBarCLI" "$APP/Contents/Helpers/hpcbar"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>HPCBar</string>
    <key>CFBundleIdentifier</key><string>dev.hpcbar.HPCBar</string>
    <key>CFBundleExecutable</key><string>HPCBar</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"
