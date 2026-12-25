<p align="center">
  <img src="docs/images/teaser.webp" width="100%" alt="A phone for your agents. Not yours. Theirs. Next to it the PhoneDibs panel from the Mac menu bar: the phone live, checkout-417 at work and install-551 waiting as number one in line.">
</p>

<h1 align="center">PhoneDibs</h1>

<p align="center">
  <b>One real Android phone for all your coding agents.</b><br>
  They call dibs, take turns, and sign in without seeing a password.<br>
  You watch it live from the Mac menu bar.
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#logins-they-use-but-never-see">Logins</a> ·
  <a href="#when-adb-drops-out">Comet</a> ·
  <a href="#where-it-stands">Status</a> ·
  <a href="SECURITY.md">Security</a> ·
  <a href="MANIFESTO.md">Manifesto</a> ·
  <a href="https://phonedibs.com">Website</a>
</p>

> Your phone knows your bank, your family and your last ten years. Agents are asking for a phone. Do not give them yours. **Give them their own:** the old Android in the drawer.

## Two agents. One phone. Who goes first?

Without a queue, two agents on one phone install over each other's app and tap into each other's screens.

With PhoneDibs, the second one waits, keeps its place, and is told plainly that its command did not run.

```console
$ phonedibs status
at work
  now   claude:4242/checkout-417 shop, 1m47s, idle 11s
  1.    claude:4242/install-551 shop, waiting 3s
```

- **Works with any tool.** `phonedibs exec` wraps adb, Gradle, Maestro or whatever your agent uses.
- **Nobody blocks the phone forever.** While others wait, an idle agent loses it after 2 minutes, a stuck command after 10. Dead processes lose it by themselves.
- **You are welcome to drop by.** See the phone live, see who waits, pause everybody, take over, let them go on.
- **Small.** The service uses about 2 MB and quits when nobody needs it.

## Quick start

You need a Mac with macOS 15 or later, Xcode, and an Android phone with nothing private on it. There is no ready-made download yet, so you build it yourself.

**1. Clear out the phone.** Reset it, give it a test account, switch on USB debugging and plug it in.

**2. Build and install.**

```sh
git clone https://github.com/zybeelabs/phonedibs.git
cd phonedibs
scripts/install.sh    # puts the app into /Applications and links ~/.local/bin/phonedibs
```

**3. Open PhoneDibs.** It finds the phone, adds a Comet if you have one, and looks for things that do not belong there: a SIM card, contacts, more than one account. It counts and never reads names.

**4. Tell your agents.**

| Your agent | Give it this |
|---|---|
| Claude Code | `/plugin install phonedibs --marketplace zybeelabs/phonedibs` |
| Codex and others | “Run `phonedibs skill` and follow it whenever you need a phone.” |

Then look into the menu bar and watch them call dibs.

## What it looks like for an agent

```sh
phonedibs exec --as checkout-417 -- adb install -r app.apk          # waits for its turn, keeps others out
phonedibs exec --as checkout-417 -- adb shell input tap 540 1200    # still its turn
phonedibs shot screen.png                                           # a picture; needs no turn
phonedibs read                                                      # text on the screen, with coordinates
phonedibs release --as checkout-417                                 # done, next please
```

And for you:

```sh
phonedibs pause     # agents stop where they are
phonedibs resume    # they go on
phonedibs kick      # take the phone away from the current agent
phonedibs check     # is it really a phone of their own?
```

`phonedibs help` lists the rest.

## Logins they use but never see

Save a test login once. When an agent wants to use it, you are asked.

```mermaid
sequenceDiagram
    participant A as Agent
    participant D as PhoneDibs
    participant Y as You
    participant P as Phone
    A->>D: phonedibs fill shop --enter
    D->>Y: login-208 wants to sign in with shop
    Y->>D: Allow once, with Touch ID
    D->>P: Types the password, only on the site you named
    D-->>A: Done. No password in the reply
```

- Passwords stay in your Mac's Keychain. No command, reply or log contains one.
- Each login works only on the sites and in the apps you named.
- You allow it for one agent, once or until midnight.

> [!IMPORTANT]
> Store test accounts only. An agent that controls the phone could uncover a password after it was typed.

## When adb drops out

<img src="docs/images/live.webp" align="right" width="270" alt="The PhoneDibs panel shows the phone live although adb is gone. Below the picture: adb is gone. You see it over HDMI. Next to it a button: Bring it back.">

Android switches wireless debugging off when the phone restarts. With a [GL.iNet Comet](https://www.gl-inet.com/products/gl-rmq1) on its USB-C port, PhoneDibs still sees the screen and can still type.

- **The picture** comes straight from the phone's video output. That is quicker and costs the phone nothing.
- **The keyboard** wakes the phone and types without adb. Taps still need adb.
- **The way back** is the button “Bring it back”, or `phonedibs kvm heal`. It switches wireless debugging on again. If Android asks whether to trust the network, it stops and leaves the answer to you.

A Comet is optional, and the phone needs video output over USB-C. A cable or Wi-Fi is enough to start.

<br clear="right">

## Where it stands

Early development. So far it has been used on a Samsung phone.

| Works today | Experimental | Not there yet |
|---|---|---|
| Queue and `phonedibs exec` | Waiting a moment when somebody touches the phone | A signed download |
| Menu bar app with live picture | Recovery after a restart of the phone | Clicking and typing in the live picture |
| Logins that agents cannot see | PiKVM instead of a Comet | An independent security review |
| GL.iNet Comet | | iPhones |

What comes next is in [the plan](docs/plan.md).

## What it does not do

- **It is not a wall.** The queue is cooperative. An agent that calls `adb` without `phonedibs` is not stopped.
- **It does not judge.** PhoneDibs decides who may use the phone, not what they do there.
- **It does not phone home.** No account, no telemetry, no cloud. Pictures of the phone stay on your Mac.
- **It does not spend money.** No cards, no wallets, no purchases, ever.

[SECURITY.md](SECURITY.md) has the details and tells you how to report a problem.

## Work on it

```sh
swift test                  # queue logic
scripts/e2e.sh              # real processes, no phone needed
```

Read [AGENTS.md](AGENTS.md) first; the rules are the same for people. The service speaks [a small JSON protocol](docs/protocol.md).

---

<p align="center">
  <a href="LICENSE">MIT licence</a> · Made by <a href="https://zybee.ai">Zybee Labs</a><br>
  <sub>Android is a trademark of Google LLC. PhoneDibs is not affiliated with Google or GL.iNet.</sub>
</p>
