#!/bin/bash
# Runs the real app for twelve seconds with two waiting agents and a connected phone. Usage: scripts/app-check.sh [FOLDER]
cd "$(dirname "$0")/.." || exit 1
out=${1:-$(mktemp -d)}; app=$PWD/.build/PhoneDibs.app/Contents; bin=$app/Helpers
"$bin/phonedibs" exec --as checkout -- sleep 9 & one=$!
until "$bin/phonedibs" status | grep -q "now .*checkout"; do sleep 0.1; done
"$bin/phonedibs" exec --as login --wait 8 -- true 2>/dev/null &
"$app/MacOS/PhoneDibs" --selftest "$out" | tee "$out/app.txt" & app=$!
sleep 4.5; footprint -p "$(pgrep -f -- '--selftest' | head -1)" | grep -oE 'Footprint: [0-9.]+ [KMG]B' | head -1
wait $app; wait $one
for a in checkout login; do "$bin/phonedibs" release --as $a >/dev/null; done
grep -q 'agent: picture=live hdmi=[a-z]*.*holder=.*checkout queue=1 yours=false' "$out/app.txt" &&
  grep -q 'paused: .*yours=true' "$out/app.txt" && grep -q 'resumed: .*yours=false' "$out/app.txt" && echo "ok    app" || { echo "FAIL  app"; exit 1; }
