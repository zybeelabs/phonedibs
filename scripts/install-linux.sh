#!/bin/sh
# Builds the command for Linux and installs it for this user only: ~/.local/lib/phonedibs, linked from ~/.local/bin.
set -eu
cd "$(dirname "$0")/.."
scripts/build-linux.sh
lib="$HOME/.local/lib/phonedibs" bin="$HOME/.local/bin"
if [ -e "$bin/phonedibs" ] && [ "$(readlink "$bin/phonedibs")" != "$lib/bin/phonedibs" ]; then
  echo "$bin/phonedibs is something else; not touching it" >&2; exit 1
fi
mkdir -p "$lib/bin" "$lib/Resources" "$bin"
# A new file each time: a running service keeps the old one until it ends.
install -m 755 .build/release/phonedibs "$lib/bin/phonedibs.new" && mv "$lib/bin/phonedibs.new" "$lib/bin/phonedibs"
install -m 644 plugin/skills/phonedibs/SKILL.md LICENSE THIRD_PARTY_NOTICES.md "$lib/Resources/"
ln -sfn "$lib/bin/phonedibs" "$bin/phonedibs"
"$bin/phonedibs" stop >/dev/null 2>&1 || true  # the next call starts the new service
echo "installed: $bin/phonedibs"
case ":$PATH:" in *":$bin:"*) ;; *) echo "$bin is not in your PATH yet" ;; esac
command -v adb >/dev/null || echo "adb is missing: install android-tools (Arch, Fedora) or adb (Debian, Ubuntu)"
