#!/bin/sh
# Downloads the pinned scrcpy server (Apache-2.0). Version and hash must match Sources/PhoneLink/Scrcpy.swift.
set -eu
version=5.2
sha=24c077cb675b72adfa759e9d46a561585201a999fba172e196de85c71aae7e56
out="$(dirname "$0")/../vendor/scrcpy-server"
check() { echo "$sha  $out" | shasum -a 256 -c - >/dev/null 2>&1; }
check && exit 0
curl -fsSL -o "$out" "https://github.com/Genymobile/scrcpy/releases/download/v$version/scrcpy-server-v$version"
check || { rm -f "$out"; echo "scrcpy server: wrong hash" >&2; exit 1; }
echo "scrcpy server $version verified"
