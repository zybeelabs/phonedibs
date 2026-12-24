#!/bin/sh
# On Linux: scripts/install-linux.sh. On a Mac: builds PhoneDibs, puts it into /Applications and makes `phonedibs` available in the terminal.
set -eu
cd "$(dirname "$0")/.."
[ "$(uname)" = Linux ] && exec scripts/install-linux.sh
scripts/bundle.sh
app=/Applications/PhoneDibs.app
if [ -e "$app" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" != ai.zybee.phonedibs ]; then
  echo "$app is something else; not touching it" >&2; exit 1
fi
rm -rf "$app.new" && ditto .build/PhoneDibs.app "$app.new"
# With a certificate of your own, macOS recognises the next build as the same app and keeps your permissions.
# It carries your name, so this copy is for this Mac only: never pass it on.
id=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
if [ -n "$id" ]; then
  codesign --force --options runtime --timestamp=none --identifier ai.zybee.phonedibs.tool --sign "$id" "$app.new/Contents/Helpers/phonedibs"
  codesign --force --options runtime --timestamp=none --sign "$id" "$app.new"
  echo "signed with your development certificate, for this Mac only"
fi
rm -rf "$app" && mv "$app.new" "$app"
mkdir -p "$HOME/.local/bin" && ln -sfn "$app/Contents/Helpers/phonedibs" "$HOME/.local/bin/phonedibs"
echo "installed: $app"
