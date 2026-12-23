# Security

## Report a problem

Please write to [hello@zybee.ai](mailto:hello@zybee.ai) and do not open a public issue. What you can expect from us: [vulnerability disclosure policy](https://zybee.ai/vulnerability-disclosure/).

## What PhoneDibs does with your data

- No account, no telemetry, no cloud. PhoneDibs talks to the adb server on your Mac and, through it, to your phone.
- The live picture is decoded only while the panel is open and is not stored. `dibs shot` writes a file that only your user can read.
- `~/.phonedibs` holds the queue state and a log. Only your user can open it.
- While the picture is shown, a pinned and verified copy of the scrcpy server runs on the phone. It is removed afterwards.

## What it does not protect against

- **Programs of the same user.** The queue relies on cooperation. A program that uses `adb` directly is not stopped, and any program of your user can pause agents or remove them from the queue.
- **What agents do.** PhoneDibs decides who may use the phone, not what they do there. Use a phone without private accounts.
- **Text on the phone.** A web page or message can contain instructions aimed at your agent.
