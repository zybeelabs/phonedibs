#!/bin/sh
# Builds .build/PhoneDibs.app with the CLI and the pinned video helper inside. Signed for this Mac only.
set -eu
cd "$(dirname "$0")/.."
scripts/fetch-scrcpy.sh
swift build -c release
app=.build/PhoneDibs.app
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"  # MacOS/phonedibs would be MacOS/PhoneDibs on most disks
cp .build/release/PhoneDibsApp "$app/Contents/MacOS/PhoneDibs"
cp .build/release/phonedibs "$app/Contents/Helpers/phonedibs"
cp plugin/skills/phonedibs/SKILL.md vendor/scrcpy-server LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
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
<key>NSLocalNetworkUsageDescription</key><string>PhoneDibs talks to your phone and, if you have one, to your KVM on this network.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
# The hardened runtime keeps foreign code out of the program that the Keychain trusts.
codesign --force --options runtime --sign - "$app/Contents/Helpers/phonedibs"
codesign --force --options runtime --sign - "$app"
if codesign -d --entitlements - "$app/Contents/Helpers/phonedibs" 2>/dev/null | grep -q get-task-allow; then echo "debuggable build" >&2; exit 1; fi
if strings -a "$app/Contents/Helpers/phonedibs" | grep -q PHONEDIBS_TEST_PRESENCE; then echo "this is a test build" >&2; exit 1; fi
echo "$app"
