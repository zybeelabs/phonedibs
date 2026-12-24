# Contributing to PhoneDibs

Thanks for helping. PhoneDibs is a small Swift project. Keep changes small and focused, avoid new dependencies, and do not add telemetry. Security and privacy come before features, speed and looks.

## Build and test

Requirements are in [README.md](README.md): macOS 15 or later, Xcode or the Swift 6 toolchain, and adb for the phone checks.

```sh
swift build
swift test
swift build -c release  # scripts/e2e.sh uses the release build
scripts/e2e.sh          # real processes, no phone needed
scripts/kvm-check.sh    # local mock servers, no hardware needed
scripts/bundle.sh       # builds .build/PhoneDibs.app
```

Phone checks:

- `scripts/app-check.sh` needs a real Android phone with USB debugging. It runs the app with two waiting agents.
- `scripts/vault-check.sh` needs a real Android phone with USB debugging. It checks the vault with invented logins and a test build.

## Hooks, privacy and commits

Enable the hooks once:

```sh
git config core.hooksPath .githooks
```

Before every commit, run the checks and commit in UTC with a GitHub noreply address:

```sh
scripts/privacy-check.sh
TZ=UTC git commit
```

`scripts/privacy-check.sh` checks files, history and the built app against your local denylist at `~/.config/phonedibs/denylist` (or `PHONEDIBS_DENYLIST`) and with gitleaks. The hooks and `scripts/privacy-check.sh` need gitleaks installed. `scripts/privacy-check.sh` also needs a local denylist (one literal private value per line) at `~/.config/phonedibs/denylist` or `PHONEDIBS_DENYLIST`; without gitleaks or the denylist the privacy check fails. Never bypass the hooks with `--no-verify`.

Follow the privacy rules in [AGENTS.md](AGENTS.md). Never commit:

- passwords, tokens, keys, certificates or their fingerprints
- real device serials, IP addresses, host names, account names, mail addresses or home folder paths
- names of customers, private repositories or internal services
- screenshots, recordings or built programs with personal content; use a clean test profile or an emulator
- payment data, wallets or purchases; agents do not spend money

Use `192.0.2.x`, `example.com` and invented serials in examples.

## Style

- Keep it small. Prefer clear code over new abstractions.
- Avoid new dependencies. Pin and verify anything that is downloaded.
- Treat data from the phone, the network and other programs as hostile: check lengths and ranges, and never put it unchecked into a shell command, a path or a terminal.
- Keep secrets in the Keychain, never in arguments, logs, replies or files.
- Create files with user data with mode 0600 and folders with 0700.
- If a security question is open, say so instead of assuming it is fine.

## Reporting

Report security issues as described in [SECURITY.md](SECURITY.md), not in a public issue. The roadmap is in [docs/plan.md](docs/plan.md).
