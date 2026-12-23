#!/bin/sh
# Builds PhoneDibs, puts it into /Applications and makes `dibs` available in the terminal.
set -eu
cd "$(dirname "$0")/.."
scripts/bundle.sh
app=/Applications/PhoneDibs.app
if [ -e "$app" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" != ai.zybee.phonedibs ]; then
  echo "$app is something else; not touching it" >&2; exit 1
fi
rm -rf "$app.new" && ditto .build/PhoneDibs.app "$app.new"
rm -rf "$app" && mv "$app.new" "$app"
mkdir -p "$HOME/.local/bin" && ln -sfn "$app/Contents/MacOS/dibs" "$HOME/.local/bin/dibs"
echo "installed: $app"
