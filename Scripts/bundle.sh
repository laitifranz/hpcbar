#!/bin/bash
# Builds a release binary and wraps it in build/HPCBar.app.
# A real bundle is needed for notifications and to hide the Dock icon.
set -euo pipefail
cd "$(dirname "$0")/.."

# The version is the latest release tag (v0.3.0 gives 0.3.0) and the build number is the count
# of commits, so neither is typed by hand. A checkout without tags builds 0.0.0. The release
# workflow passes both: VERSION=0.3.0 BUILD=3 ./Scripts/bundle.sh
if [ -z "${VERSION:-}" ]; then
    TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
    VERSION="${TAG#v}"
    VERSION="${VERSION:-0.0.0}"
fi
if [ -z "${BUILD:-}" ]; then
    BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
fi

swift build -c release
APP=build/HPCBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
BIN="$(swift build -c release --show-bin-path)"
cp "$BIN/HPCBar" "$APP/Contents/MacOS/HPCBar"
# The command-line tool. Not in MacOS/, where "hpcbar" and "HPCBar" would be the same file.
cp "$BIN/HPCBarCLI" "$APP/Contents/Helpers/hpcbar"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The translations: one folder per language. Their presence is what tells macOS which languages
# the app speaks; en.lproj is there so that English is one of them.
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>HPCBar</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleIdentifier</key><string>io.github.laitifranz.hpcbar</string>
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
echo "Built $APP, version $VERSION ($BUILD)"
