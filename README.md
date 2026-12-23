# PhoneDibs

by [Zybee Labs](https://zybee.ai)

**Your agents call dibs on your phone.** One real Android phone, many coding agents, one queue.

> Early development. The queue, `dibs exec` and a first menu bar app with live picture work today. So do logins that agents can use without seeing them. Scripts and KVM support are being built; see [the plan](docs/plan.md).

```sh
dibs exec -- adb shell input tap 540 1200   # waits for its turn, keeps others out meanwhile
dibs fill shop --enter                      # sign in with a stored login, after you allowed it
dibs status                                 # who has the phone, who waits
dibs pause                                  # you need the phone, agents stop where they are
dibs resume                                 # they go on
```

Two agents on one phone install over each other's app and tap into each other's screens. With `dibs`, the second one waits, keeps its place, and is told plainly that its command did not run.

- **Works with any tool.** `dibs exec` wraps adb, Gradle, Maestro or whatever your agent uses.
- **Nobody blocks the phone forever.** Dead processes, idle agents and stuck commands lose it by themselves.
- **You come first.** Touch the phone and the agents stop; they go on 30 seconds after your last touch. `dibs pause` freezes the running command, and `dibs resume` lets it go on.
- **Agents sign in without seeing your password.** `dibs fill shop` types a stored login into the field with the cursor. Each login works only on the sites and in the apps you named, and the first time you have to allow it.
- **Small.** The service uses about 2 MB and quits when nobody needs it. (`scripts/e2e.sh memory` measures it.)

## Build

Needs macOS 15 or later and Xcode.

```sh
swift build -c release && .build/release/dibs help
swift test                  # queue logic
scripts/e2e.sh              # real processes, no phone needed
```

## Limits

The queue is cooperative: an agent that calls `adb` without `dibs` is not stopped. It is not a security boundary between programs of the same user.

## Security and privacy

No account, no telemetry, no cloud. Pictures of your phone stay on your Mac. How to report a problem, and what PhoneDibs does not protect against: [SECURITY.md](SECURITY.md).

## Licence

MIT, © Zybee Labs
