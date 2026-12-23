# Rules for working on PhoneDibs

PhoneDibs is a public project of Zybee Labs, a security company. Security and privacy come before features, speed and looks.

## Never in this repository

This covers code, tests, docs, commit messages, screenshots, recordings and built programs:

- passwords, tokens, keys, certificates or their fingerprints
- real device serials, IP addresses, host names, account names, mail addresses or home folder paths
- names of customers, private repositories or internal services
- pictures of a real phone with personal content; use a clean test profile or an emulator

Examples use `192.0.2.x`, `example.com` and invented serials.

## Never as a feature

Agents do not spend money. No payment data, no wallets, no purchases.

## Before every commit

1. `swift test` and `scripts/e2e.sh`; `scripts/app-check.sh` after changes to the app; `scripts/vault-check.sh` after changes to the vault, the page check or the protocol. Both need a phone.
2. `scripts/privacy-check.sh`
3. `TZ=UTC git commit` with a GitHub noreply address. The hooks need `git config core.hooksPath .githooks` once.

Never bypass the hooks with `--no-verify`. Never push, publish, release or add a remote unless the maintainer asked for exactly that.

## Code

- Treat everything from the phone, the network and other programs as hostile: check lengths and ranges, and never put it unchecked into a shell command, a path or a terminal.
- Files with user data are created with mode 0600, folders with 0700.
- Secrets belong in the Keychain, never in arguments, logs, replies or files.
- Check a KVM's certificate on the same connection, before the password is sent.
- Pin and verify everything that is downloaded. Avoid new dependencies.
- No telemetry.
- If a security question is open, say so instead of assuming it is fine.
