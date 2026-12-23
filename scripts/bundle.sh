#!/bin/sh
# Builds .build/PhoneDibs.app with the CLI and the pinned video helper inside. Signed for this Mac only.
set -eu
cd "$(dirname "$0")/.."
scripts/fetch-scrcpy.sh
swift build -c release
app=.build/PhoneDibs.app
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/PhoneDibsApp "$app/Contents/MacOS/PhoneDibs"
cp .build/release/dibs "$app/Contents/MacOS/dibs"
cp vendor/scrcpy-server LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cat >"$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>ai.zybee.phonedibs</string>
<key>CFBundleName</key><string>PhoneDibs</string>
<key>CFBundleExecutable</key><string>PhoneDibs</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$app/Contents/MacOS/dibs"
codesign --force --sign - "$app"
echo "$app"
