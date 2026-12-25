#!/bin/sh
# Compile ChargeWatts.app dans ce dossier.
set -e
cd "$(dirname "$0")"
APP=ChargeWatts.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 *.swift -o "$APP/Contents/MacOS/ChargeWatts"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.chargewatts</string>
<key>CFBundleName</key><string>ChargeWatts</string>
<key>CFBundleExecutable</key><string>ChargeWatts</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
