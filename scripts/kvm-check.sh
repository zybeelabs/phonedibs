#!/bin/bash
# Checks that a KVM password reaches only the confirmed device. Uses imitations of a KVM on this Mac, no hardware.
cd "$(dirname "$0")/.." || exit 1
swift build --product kvmprobe >/dev/null || exit 1
probe=$(swift build --show-bin-path)/kvmprobe; mock=$PWD/Tests/mock/kvm.py
work=$(mktemp -d); cd "$work" || exit 1; bad=0
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$work"' EXIT
ok() { echo "ok    $1"; }
no() { echo "FAIL  $1"; bad=1; }
for n in real fake; do openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$n" -keyout $n.key -out $n.crt 2>/dev/null; done
python3 "$mock" 18443 real.crt real.key real.log & python3 "$mock" 18444 fake.crt fake.key fake.log & python3 "$mock" 18445 real.crt real.key redirect.log redirect &
for _ in $(seq 50); do curl -sk -o /dev/null https://localhost:18444/ && curl -sk -o /dev/null https://localhost:18445/ && break; sleep 0.1; done
rm -f ./*.log; secret='p&w+1 x'

mark=$("$probe" look localhost:18443); want=$(openssl x509 -in real.crt -outform der | shasum -a 256 | cut -d' ' -f1)
[ "$mark" = "$want" ] && ok "the fingerprint is the certificate's" || no "fingerprint $mark"
[ ! -e real.log ] && ok "looking at a certificate sends nothing" || no "looking sent: $(cat real.log)"
[ "$("$probe" is localhost:18443)" = true ] && ok "a KVM is recognised without a login" || no "not recognised"

rm -f ./*.log
out=$(echo "$secret" | "$probe" login localhost:18443 "$mark"); [[ $out == "in keyboard=true picture=false" ]] && ok "login with a cookie, as on a PiKVM" || no "login: $out"
grep -q 'send_shortcut?keys=MetaLeft,KeyI' real.log && grep -q 'print?limit=0&keymap=en-us a+b c' real.log && ok "keys and text arrive" || no "keys: $(cat real.log)"

out=$(echo "$secret" | "$probe" login localhost:18444 "$mark")
[[ $out == *"another certificate"* ]] && [ ! -e fake.log ] && ok "a false KVM gets nothing, not even a request" || no "false KVM: $out / $(cat fake.log 2>/dev/null)"
out=$(echo "$secret" | "$probe" login localhost:18445 "$mark")
[[ $out == error* ]] && [ ! -e fake.log ] && ok "a redirect does not carry the login elsewhere" || no "redirect: $out / $(cat fake.log 2>/dev/null)"
out=$(echo wrong-one | "$probe" login localhost:18443 "$mark"); [[ $out == *"did not accept"* && $out != *wrong-one* ]] && ok "a wrong password gives a plain error" || no "wrong password: $out"
for h in 'localhost/x' 'a b' 'user@localhost' 'localhost:18443/api?x=' ''; do out=$("$probe" look "$h" 2>&1); [[ $out == *"not an address"* ]] || no "accepted address '$h'"; done; ok "odd addresses are refused"
exit $bad
