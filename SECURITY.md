# Security

## Report a problem

Please write to [hello@zybee.ai](mailto:hello@zybee.ai) and do not open a public issue. What you can expect from us: [vulnerability disclosure policy](https://zybee.ai/vulnerability-disclosure/).

## What PhoneDibs does with your data

- No account, no telemetry, no cloud. PhoneDibs talks to the adb server on your Mac and, through it, to your phone.
- The live picture is decoded only while the panel is open and is not stored. `phonedibs shot` writes a file that only your user can read.
- `~/.phonedibs` holds the queue state and a log. Only your user can open it.
- While the picture is shown, a pinned and verified copy of the scrcpy server runs on the phone. It is removed afterwards.

## Logins

- **Agents use logins, they do not get them.** No command, reply, log or error message contains a stored password or user name.
- **Storage:** the login keychain of your Mac. macOS refuses other programs that try to read an entry unless you allow it.
- **Changes need you.** Saving, copying, deleting and allowing are confirmed with Touch ID or your Mac password. An agent can start such a dialog but cannot answer it.
- **Bound to a place.** A login is typed only on the exact sites (HTTPS) and in the apps you named. Android reports the app and the kind of field. In Chrome, PhoneDibs checks the address in a separate script world that the page cannot influence, and if the page changes in between, nothing is typed. Browsers cannot be named as an app.
- **Bound to an agent.** Permission is for one agent and one login, once or until midnight. It is forgotten when the service restarts.
- **Sealed program.** The hardened runtime of macOS keeps other programs from loading code into PhoneDibs.
- **On its way** the password travels over a socket, never in a command line.

## KVM

- **One device, one certificate.** You confirm the fingerprint of the KVM's certificate once. After that PhoneDibs compares it on every connection, before the first byte is sent. A device with another certificate gets nothing, not even a request, and redirects are not followed. `scripts/kvm-check.sh` tries this with imitations.
- **The password** is in the Keychain and is used by the service only. No command returns it, and `phonedibs fill` cannot reach it.
- **Searching** looks at the Mac's own networks (/24) for devices that answer on port 443, and only when you ask for it or when a known KVM has a new address.
- **Whoever controls the KVM controls the phone.** Give the KVM a strong password of its own and do not expose it to the internet.
- **Questions of the phone stay yours.** If Android asks whether to allow debugging on a new network, PhoneDibs stops and tells you.

## Linux

The Linux version has the queue and the picture, and refuses everything that needs a password:

- **No stored logins.** On a Mac, the Keychain keeps other programs of the same user away from an entry. The usual keyrings on Linux generally give an unlocked entry to any program of the user, agents included. Until there is a better place, `vault` and `fill` do not exist there.
- **No KVM.** Checking its certificate on the same connection, before the password is sent, is written for macOS only.
- **The picture** comes from Android's own `screencap`; nothing is copied to the phone.
- The service asks the kernel who is connecting, as on a Mac.

## What remains

An agent that controls the phone could uncover a password after it was typed, for example with the eye symbol next to the field or through Chrome's developer tools. PhoneDibs also trusts that an installed app is genuine. **Store test accounts only.**

PhoneDibs does not handle payments and never will: no cards, no wallets, no purchases.

## What it does not protect against

- **Programs of the same user.** The queue relies on cooperation. A program that uses `adb` directly is not stopped, and any program of your user can pause agents or remove them from the queue.
- **What agents do.** PhoneDibs decides who may use the phone, not what they do there. Use a phone without private accounts.
- **Text on the phone.** A web page or message can contain instructions aimed at your agent.
