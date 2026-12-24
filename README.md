# PhoneDibs

by [Zybee Labs](https://zybee.ai) · [phonedibs.com](https://phonedibs.com)

**A phone for your agents. Not yours. Theirs.**

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)](docs/plan.md)
[![Swift 6](https://img.shields.io/badge/Swift-6-orange)](Package.swift)
[![License: MIT](https://img.shields.io/badge/License-MIT-green)](LICENSE)
[![Website](https://img.shields.io/badge/Website-phonedibs.com-blue)](https://phonedibs.com)

> Early development. The queue, `phonedibs exec`, the menu bar app with live picture and logins that agents can use without seeing them work today. `phonedibs shot` and `phonedibs read` are done; the rest of the planned CLI flows are still ahead, the app is not signed with a Developer ID or notarised yet, and an independent security review is still to come. The Comet works; PiKVM support has only been tried against an imitation. See [the plan](docs/plan.md).

Take the old Android out of the drawer, give it an account of its own and plug it in. Your coding agents install, tap, test and sign in on it. When several want it, they call dibs. You look over their shoulder from the menu bar. [Why they need their own](MANIFESTO.md)

Several agents sharing one phone step on each other: one installs over another's app, one taps into another's screen, one leaves the phone locked or stuck. With `phonedibs`, the second agent waits, keeps its place, and is told plainly when its command did not run.

```sh
phonedibs exec -- adb shell input tap 540 1200   # waits for its turn, keeps others out meanwhile
phonedibs fill shop --enter                      # sign in with a stored login, after you allowed it
phonedibs status                                 # who has the phone, who waits
phonedibs pause                                  # agents stop where they are
phonedibs resume                                 # they go on
```

## Features

- **A queue that wraps any tool.** `phonedibs exec` waits for the phone and keeps other agents out while the command runs. It works with adb, Gradle, Maestro or whatever your agent uses.
- **Nobody blocks the phone forever.** Dead processes, idle agents and stuck commands lose the phone by themselves.
- **You are welcome to drop by.** Watch live from the menu bar, wherever the phone lies. `phonedibs pause` and `phonedibs resume` stop the agents for a while. Experimental: they also wait a moment when somebody touches the phone.
- **Agents sign in without seeing a password.** Logins live in the macOS Keychain. Saving, deleting and allowing use Touch ID or your Mac password. A login works only on the sites and in the apps you named, and the first time an agent wants to use it, you have to allow it. No command, reply, log or error message contains a stored password or user name.
- **A phone of their own.** `phonedibs check` looks for things that do not belong there: a SIM card, contacts, more than one account. It counts and never reads names.
- **Sees the phone even without adb.** With a GL.iNet Comet, or a PiKVM (experimental), the picture comes over HDMI, which is quicker and costs the phone nothing, and the keyboard works over USB even when adb is gone. `phonedibs kvm heal` tries to switch Wireless debugging back on after a restart; it stops on purpose if Android asks about the network. PiKVM support has only been tried against an imitation.
- **Small.** The service starts on demand, uses about 2 MB and quits when nobody needs it. (`scripts/e2e.sh memory` measures it.)
- **Local by design.** No account, no telemetry, no cloud.

## Commands

| Command | What it does |
|---|---|
| `phonedibs status [--json]` | Who has the phone and who waits. |
| `phonedibs setup [kvm]` | Open the setup window. |
| `phonedibs exec [--] COMMAND ...` | Wait for the phone, run `COMMAND`, keep others out meanwhile. |
| `phonedibs acquire` / `phonedibs release` | Wait for the phone and keep it between commands / done, the next one may go. |
| `phonedibs shot FILE.png [--sharp]` | Picture of the screen; needs no turn. `--sharp`: from the phone itself. |
| `phonedibs fill NAME [--enter]` / `phonedibs fill NAME --user` | Type a stored password into the field with the cursor (optionally followed by Enter) / type its user name. |
| `phonedibs vault list` | Names of the stored logins. |
| `phonedibs vault add NAME --user USER [--site HOST] [--app ID]` | Add a login. For a person, with Touch ID. |
| `phonedibs vault remove NAME` | Remove a login. For a person, with Touch ID. |
| `phonedibs vault allow\|today\|deny ID` | Answer an agent that wants to sign in. |
| `phonedibs pause` / `phonedibs resume` | Agents stop where they are / go on. |
| `phonedibs kick` | Take the phone away from the current agent. |
| `phonedibs skill` | Print instructions for an agent. |
| `phonedibs check` | Check whether it is really a phone of their own. |
| `phonedibs read` | Text on the screen with coordinates. |
| `phonedibs kvm` | Comet or PiKVM; see `phonedibs kvm help`. |
| `phonedibs help` | Print the usage text. |

`--as NAME` tells subagents of one session apart. `--wait SECONDS` sets how long to wait for a turn, 90 by default.

Exit codes: `69` service unreachable, `70` phone lost while running, `75` not run because still waiting.

## Architecture

```mermaid
flowchart LR
    agents["Agents and scripts"] --> cli["phonedibs CLI"]
    cli -->|"JSON lines"| socket["Unix socket<br/>~/.phonedibs/s"]
    app["PhoneDibsApp<br/>menu bar"] -->|"status and controls"| socket
    socket --> service["phonedibs service<br/>queue / broker"]
    service --> adb["adb / scrcpy"]
    service --> vault["Keychain vault"]
    app -->|"live picture"| adb
    adb --> phone["Android phone"]
    service -.->|"optional"| kvm["GL.iNet Comet / PiKVM"]
    kvm -.->|"HDMI video / USB keyboard"| phone
```

- **PhoneDibsCore:** queue and broker rules, the wire protocol and Unix-socket connection, vault entry checks, settings.
- **PhoneLink:** adb, scrcpy mirroring, screen snapshots, text recognition, the phone safety check and KVM support.
- **phonedibs CLI and service:** the command-line client, the on-demand background service, Keychain access and setup.
- **PhoneDibsApp:** the menu bar app with live picture, queue and pause controls, setup and login windows.

The socket protocol is documented in [docs/protocol.md](docs/protocol.md).

## Requirements

- **Mac:** macOS 15 or later on Apple silicon. Intel is best effort. See [docs/plan.md](docs/plan.md).
- **Build tools:** Xcode or the Swift 6 toolchain.
- **Phone:** an Android phone with Android 11 or later, over USB or Wi-Fi. Android 8 to 10 over USB is best effort. USB debugging must be enabled, and adb (Android platform tools) must be available.
- **Optional KVM:** a GL.iNet Comet, or a PiKVM (experimental; not yet confirmed on real hardware). It needs a phone with video output over USB-C.

Use a phone without private accounts and store test accounts only.

## Quickstart

```sh
git clone https://github.com/zybeelabs/phonedibs.git
cd phonedibs
scripts/install.sh
phonedibs setup
swift test
scripts/e2e.sh
```

`scripts/install.sh` builds the app, puts it into `/Applications` and links `phonedibs` into `~/.local/bin` (make sure that folder is on your `PATH`). On first launch, or with `phonedibs setup`, the app walks you through the guided setup: connecting the phone, adding an optional Comet or PiKVM, a short security check and telling your agents. `swift test` runs the unit tests; `scripts/e2e.sh` runs real processes and needs no phone.

There is no release yet, so you build it yourself. `scripts/bundle.sh` signs the app ad hoc for this Mac only. `scripts/install.sh` re-signs it with your Apple Development certificate if it finds one. The app is not signed with a Developer ID and is not notarised by Apple, so macOS may warn on first launch. A build signed with your own certificate carries your name; keep it on this Mac and do not pass it on.

## Tell your agents

- **Claude Code:** `/plugin install phonedibs --marketplace zybeelabs/phonedibs`. The plugin is part of this repository and works once it is installed and the `phonedibs` command is on your `PATH`.
- **Codex and others:** `phonedibs skill` prints the instructions, for example for your `AGENTS.md`.

## Limits

The queue is cooperative: an agent that calls `adb` without `phonedibs` is not stopped. It is not a security boundary between programs of the same user.

## Security and trust model

No account, no telemetry, no cloud. Pictures of your phone stay on your Mac. Logins live in the macOS Keychain; agents may use them after you approve, but never see them. The queue is cooperative, not a security boundary between programs of the same user.

Read [SECURITY.md](SECURITY.md) for what PhoneDibs does with your data, the trust model, what remains uncovered and how to report a problem. Read [MANIFESTO.md](MANIFESTO.md) for the principles behind it.

## Roadmap

See [docs/plan.md](docs/plan.md) for milestones, compatibility goals and known gaps.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Security reporting

Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Please do not open a public issue.

## Licence

MIT, © Zybee Labs. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

[phonedibs.com](https://phonedibs.com)
