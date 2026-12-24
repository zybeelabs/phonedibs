# PhoneDibs

by [Zybee Labs](https://zybee.ai)

**A phone for your agents.** Not yours. Theirs.

Take the old Android out of the drawer, give it an account of its own and plug it in. Your coding agents install, tap, test and sign in on it. When several want it, they call dibs. You look over their shoulder from the menu bar. [Why they need their own](MANIFESTO.md)

> Early development. The queue, `phonedibs exec` and a first menu bar app with live picture work today. So do logins that agents can use without seeing them. The Comet works too; PiKVM support still waits for somebody with the hardware. Scripts are being built; see [the plan](docs/plan.md).

```sh
phonedibs exec -- adb shell input tap 540 1200   # waits for its turn, keeps others out meanwhile
phonedibs fill shop --enter                      # sign in with a stored login, after you allowed it
phonedibs status                                 # who has the phone, who waits
phonedibs pause                                  # agents stop where they are
phonedibs resume                                 # they go on
```

Two agents on one phone install over each other's app and tap into each other's screens. With `phonedibs`, the second one waits, keeps its place, and is told plainly that its command did not run.

- **A phone of their own.** `phonedibs check` looks for things that do not belong there: a SIM card, contacts, more than one account. It counts and never reads names.
- **Works with any tool.** `phonedibs exec` wraps adb, Gradle, Maestro or whatever your agent uses.
- **Nobody blocks the phone forever.** Dead processes, idle agents and stuck commands lose it by themselves.
- **You are welcome to drop by.** Watch live from the menu bar, wherever the phone lies. `phonedibs pause` and `phonedibs resume` stop the agents for a while. (Experimental: they also wait a moment when somebody touches the phone.)
- **Agents sign in without seeing your password.** `phonedibs fill shop` types a stored login into the field with the cursor. Each login works only on the sites and in the apps you named, and the first time you have to allow it.
- **Sees the phone even without adb.** With a GL.iNet Comet, or a PiKVM (experimental), the picture always comes over HDMI, which is quicker and costs the phone nothing, and the keyboard works over USB even when adb is gone. `phonedibs kvm heal` switches Wireless debugging back on after a restart.
- **Small.** The service uses about 2 MB and quits when nobody needs it. (`scripts/e2e.sh memory` measures it.)

## Tell your agents

- **Claude Code:** `/plugin install phonedibs --marketplace zybeelabs/phonedibs` (works once this repository is public)
- **Codex and others:** `phonedibs skill` prints the instructions, for example for your `AGENTS.md`.

## Install

No release yet, so you build it yourself. The app then asks for everything it needs: the phone, a Comet or PiKVM if you have one, and a short security check. Needs macOS 15 or later and Xcode.

```sh
scripts/install.sh          # builds, puts the app into /Applications and links `phonedibs`
swift test                  # queue logic
scripts/e2e.sh              # real processes, no phone needed
```

### Linux (experimental)

The command works without the app: `status`, `exec`, `acquire`, `release`, `shot`, `check`, `pause`, `resume`, `kick`, `skill` and the pause on touch. Missing so far: the app, `read`, stored logins (`vault`, `fill`) and KVMs. [SECURITY.md](SECURITY.md#linux) says why.

```sh
sudo pacman -S android-tools android-udev   # Arch; Debian and Ubuntu: sudo apt install adb
scripts/install.sh                          # needs Swift 6 or Docker; installs into ~/.local
phonedibs check
```

"No phone connected"? Run `adb devices`. `unauthorized` means that the phone is asking whether to trust this computer; for `no permissions`, plug it in again after installing the packages.

For a live picture, install `scrcpy` from your distribution and run `scrcpy --no-control`. Clicks in a scrcpy window do not pause the agents, so run `phonedibs pause` before you take control that way.

## Limits

The queue is cooperative: an agent that calls `adb` without `phonedibs` is not stopped. It is not a security boundary between programs of the same user.

## Security and privacy

No account, no telemetry, no cloud. Pictures of your phone stay on your Mac. How to report a problem, and what PhoneDibs does not protect against: [SECURITY.md](SECURITY.md).

## Licence

MIT, © Zybee Labs
