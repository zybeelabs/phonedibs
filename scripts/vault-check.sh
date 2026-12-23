#!/bin/bash
# Checks the vault on a real phone with invented logins and a local page that tries to cheat. Uses a special build
# (PHONEDIBS_TEST) that answers Touch ID by itself and keeps its Keychain entries apart from real ones.
cd "$(dirname "$0")/.." || exit 1
swift build -Xswiftc -DPHONEDIBS_TEST --product phonedibs --scratch-path .build/test >/dev/null || exit 1
phonedibs=$(swift build -Xswiftc -DPHONEDIBS_TEST --scratch-path .build/test --show-bin-path)/phonedibs
phone=$(adb devices | awk 'NR>1&&$2=="device"{print $1; exit}'); [ -n "$phone" ] || { echo "no phone"; exit 1; }
work=$(mktemp -d); cd "$work" || exit 1
export PHONEDIBS_HOME=h PHONEDIBS_TOUCH=0 PHONEDIBS_TEST_PRESENCE=yes
secret='Inv3nted-P4ss! #{x}'; bad=0
ok() { echo "ok    $1"; }
no() { echo "FAIL  $1"; bad=1; }
expect() { local want=$1 text=$2 name=$3; shift 3; out=$("$@" 2>&1); code=$?; echo "$out" >>all
  [ $code -eq "$want" ] && [[ $out == *"$text"* ]] && ok "$name" || no "$name (exit $code: $out)"; }
cat >index.html <<'P'
<!doctype html><meta name=viewport content="width=device-width"><title>start</title><style>input{position:fixed;left:0;width:100%;height:20vh;font-size:20px}</style>
<input id=u style="top:0" placeholder=user><input id=p type=password style="top:22vh" placeholder=password>
<script>
const real = p;
Object.defineProperty(document, "activeElement", {get: () => real});           // lies about the cursor
Object.defineProperty(Location.prototype, "hostname", {get: () => "accounts.example.com"});
String.prototype.endsWith = () => true; Function.prototype.call = () => true;
u.oninput = () => document.title = "user " + u.value.length;
p.oninput = () => document.title = "len " + p.value.length;
p.onkeydown = e => { if (e.key === "Enter") document.title = "sent " + p.value.length };
</script>
P
python3 -m http.server 8765 --bind 127.0.0.1 >/dev/null 2>&1 & web=$!
finish() { for e in shop other; do "$phonedibs" vault remove $e; done; "$phonedibs" stop; kill $web
  adb -s "$phone" reverse --remove tcp:8765; adb -s "$phone" forward --remove tcp:27601; rm -rf "$work"; }
trap 'finish >/dev/null 2>&1' EXIT
title() { sleep 0.6; curl -s -m 4 http://127.0.0.1:27601/json | python3 -I -c "import json,sys; print(next(t['title'] for t in json.load(sys.stdin) if t['type']=='page'))"; }
tap() { adb -s "$phone" shell input tap 500 "$1"; sleep 1.2; }

adb -s "$phone" reverse tcp:8765 tcp:8765 >/dev/null; adb -s "$phone" forward tcp:27601 localabstract:chrome_devtools_remote >/dev/null
adb -s "$phone" shell "input keyevent 224; wm dismiss-keyguard; am start -a android.intent.action.VIEW -d http://localhost:8765/ -p com.android.chrome --es com.android.browser.application_id phonedibs-test" >/dev/null; sleep 2.5

echo "$secret" | expect 0 "saved shop" "a login is saved" "$phonedibs" vault add shop --user someone@example.com --site localhost
echo "$secret" | expect 0 "saved other" "a login for another site is saved" "$phonedibs" vault add other --user x --site accounts.example.com
expect 0 "shop" "the list shows names" "$phonedibs" vault list
tap 900
expect 75 "do not have the phone" "without a turn nothing is typed" "$phonedibs" fill shop --as a
"$phonedibs" acquire --as a >/dev/null
expect 1 "may not be used in localhost" "a login for another site is refused, although the page lies" "$phonedibs" fill other --as a
expect 75 "nobody has allowed it" "without permission nothing is typed" "$phonedibs" fill shop --as a --wait 1
[ "$(title)" = start ] && ok "the page got nothing so far" || no "the page got something: $(title)"
( for _ in $(seq 40); do "$phonedibs" vault allow 2 >/dev/null 2>&1 && break; sleep 0.1; done ) &
expect 0 "typed the password of shop in localhost" "after permission it is typed" "$phonedibs" fill shop --as a --wait 8
[ "$(title)" = "len ${#secret}" ] && ok "the page got the whole password" || no "the page got: $(title)"
( for _ in $(seq 40); do "$phonedibs" vault today 3 >/dev/null 2>&1 && break; sleep 0.1; done ) &
expect 0 "typed" "one permission is used up, a new one is asked for" "$phonedibs" fill shop --as a --wait 8
expect 0 "typed" "for today it does not ask again" "$phonedibs" fill shop --as a --enter --wait 1
[ "$(title)" = "sent ${#secret}" ] && ok "Enter follows at once" || no "after Enter: $(title)"
tap 480
expect 1 "not in a password field" "never into a visible field, although the page lies" "$phonedibs" fill shop --as a
expect 0 "typed the user name" "the user name goes into a text field" "$phonedibs" fill shop --as a --user
"$phonedibs" release --as a >/dev/null; "$phonedibs" acquire --as b >/dev/null; tap 900
( for _ in $(seq 40); do "$phonedibs" vault deny 4 >/dev/null 2>&1 && break; sleep 0.1; done ) &
expect 1 "refused this" "another agent has to ask, and no means no" "$phonedibs" fill shop --as b --wait 8

cat >read.swift <<'S'
import Foundation
import Security
SecKeychainSetUserInteractionAllowed(false)
var found: CFTypeRef?
let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "phonedibs-test.shop", kSecReturnData: true]
let status = SecItemCopyMatching(q as CFDictionary, &found)
print(status == errSecSuccess ? "READ" : "blocked \(status)")
S
swiftc read.swift -o read 2>/dev/null; foreign=$(./read)
[[ $foreign == blocked* ]] && ok "another program cannot read the Keychain entry ($foreign)" || no "another program reads the entry: $foreign"
cat all h/log h/state.json | grep -qF "$secret" && no "the password shows up in an answer, log or state file" || ok "the password is in no answer, log or state file"
exit $bad
