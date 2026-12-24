#!/bin/sh
# Builds .build/release/phonedibs for Linux. Uses Swift if it is installed, otherwise the official image, pinned and without network.
# Usage: scripts/build-linux.sh [test]
set -eu
cd "$(dirname "$0")/.."
image=swift@sha256:0c3cb5ee1d26d362bed002529027e9eda5389bd67319a2bb0734ede78be6e122  # 6.2
local=$(command -v swift || true)
swift() {
  if [ -n "$local" ]; then command swift "$@"; else
    docker run --rm --init --network none --cap-drop ALL --security-opt no-new-privileges \
      -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:$PWD" -w "$PWD" "$image" swift "$@"
  fi
}
if [ "${1:-}" = test ]; then swift test; else swift build -c release --static-swift-stdlib -Xlinker -s --product phonedibs; fi
