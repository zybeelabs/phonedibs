#!/bin/bash
# Checks files, the whole history and the built app for secrets and private values. Runs before every push.
cd "$(dirname "$0")/.." || exit 1
list=${PHONEDIBS_DENYLIST:-$HOME/.config/phonedibs/denylist}
bad=0
ok() { echo "ok    $1"; }
no() { echo "FAIL  $1"; bad=1; }
[ -s "$list" ] || { no "no denylist at $list"; exit 1; }

found=$(git ls-files -co --exclude-standard -z | xargs -0 grep -liF -f "$list" --)
[ -z "$found" ] && ok "files" || no "private values in: $found"
git ls-files -co --exclude-standard | grep -qiF -f "$list" && no "private values in file names" || ok "file names"
git ls-files | grep -qE '^private/|\.(p12|p8|pem|key|mobileprovision)$' && no "files that must not be tracked" || ok "nothing private is tracked"

history=$(git log --all -p --format='%an %ae %cn %ce%n%B')
grep -qiF -f "$list" <<<"$history" && no "private values in the history" || ok "history"
git log --all --format='%ae%n%ce' | grep -qv '@users\.noreply\.github\.com$' && no "real mail addresses in commits" || ok "mail addresses"
git log --all --format='%ad %cd' --date=format:%z | grep -qv '^+0000 +0000$' && no "time zone in commits" || ok "time zones"

if ! command -v gitleaks >/dev/null; then
  no "gitleaks is not installed"
elif gitleaks git --no-banner --redact --log-level error . && gitleaks dir --no-banner --redact --log-level error Sources; then
  ok "gitleaks"
else
  no "gitleaks"
fi

app=.build/PhoneDibs.app/Contents
if [ -d "$app" ]; then
  text=$(strings -a "$app"/MacOS/* "$app"/Helpers/* "$app/Info.plist")
  if ! grep -q scrcpy <<<"$text"; then no "the check cannot read the programs"
  elif grep -qiF -f "$list" <<<"$text"; then no "private values in the built app"
  else ok "built app"; fi
fi
exit $bad
