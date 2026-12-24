# Plan

PhoneDibs gives your agents a phone of their own: one real Android phone that several coding agents share, while you look over their shoulder from the menu bar. Why: [the manifesto](../MANIFESTO.md).

## Decisions

- **Swift for everything.** macOS already contains video decoding, text recognition, the Keychain and a JavaScript engine. Bare test services used 1.5 MB in Rust, 2 MB in Swift and 8 MB in Python; Python with the libraries this job needs used 53 MB before doing any work.
- **A small service, separate from the app.** The CLI works without the app. The service starts on demand and quits when idle.
- **Heavy work in short-lived processes.** Video is decoded only while somebody looks at it.
- **Scripts instead of single calls.** In 4,100 logged commands a phone action took 0.4 s, and the pause between two agent calls 4.6 s (medians). `phonedibs run` will run a whole JavaScript flow in one call.
- **Android first.** iPhones, accounts, cloud and several phones at once are not part of version 1.

## Milestones

| | Contents | Done when |
|---|---|---|
| **M0** ✅ | Queue, service, CLI, secret checks | Never two holders in 100 competing runs; service under 15 MB |
| **M1** ✅ | Menu bar app with live picture, queue and pause; logins that agents use without seeing them; Claude Code plugin | `scripts/app-check.sh` and `scripts/vault-check.sh` pass on a real phone |
| **M2** (`shot`, `read` ✅) | Click and type in the live picture; `run`, `ui`, `tap`, `type`, `web`, `install`, `log` | A week of daily use without the old tooling |
| **M3** (Comet ✅) | KVM: GL.iNet Comet, PiKVM (experimental, tried only against an imitation) | Picture and keyboard without adb; adb comes back after a reboot |
| **M4** (setup ✅) | Setup, pairing by QR code, signed and notarised app, icon, Homebrew | A newcomer gets from install to first tap in 10 minutes |
| **M5** | Beta | Three outside users, two phones that are not Samsung, one PiKVM |
| **M6** | Release | |

Not confirmed yet:

- The pause on touch has only been tested with made-up sensor lines, not with a real finger.
- PiKVM has only been tested against an imitation.
- `phonedibs kvm heal` works up to Android's question about the network, where it stops on purpose. A run after a real restart of the phone is missing.
- On Linux, the pause on touch has only been tried against an imitation of adb.
- The public skill has not been tried by an agent yet.

Known gaps:

- If a shell kills `phonedibs exec` with SIGKILL, the wrapped command keeps running without the phone being reserved.
- Tools with a service of their own are not stopped by a pause until their next command.
- "Allow once" covers one field, not a whole sign-in.

Before the first release: an independent security review, automatic tests on GitHub, a notarised app.

## Compatibility goal for version 1

| | Supported | Best effort |
|---|---|---|
| Android | 11 and later, USB and Wi-Fi | 8 to 10 over USB |
| KVM | GL.iNet Comet | PiKVM V3/V4 until an owner has confirmed it |
| macOS | 15 and later, Apple silicon | Intel |
| Linux | | The command without app, `read`, logins and KVM; x86-64 |

A KVM needs a phone with video output over USB-C. With one, the picture always comes over HDMI (0.8 s for a picture instead of 1.3 s in our tests); `phonedibs shot --sharp` still asks the phone itself. Without a KVM the picture comes from [scrcpy](https://github.com/Genymobile/scrcpy).

## Security

- KVM passwords live in the Keychain and never appear in a reply, a log or a command line.
- A KVM's certificate is shown on first use and pinned. It is checked on the same connection before the password is sent.
- Replay clips are off by default, stay on the Mac and are never uploaded. There is no telemetry.
- Every commit is checked for secrets and against a private denylist outside the repository.
