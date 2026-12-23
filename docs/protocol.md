# Protocol v1

One JSON object per line over the Unix socket `~/.phonedibs/s`. Only the same user can connect. A connection carries one request.

```json
{"v":1,"op":"run","step":"adb","wait":90,"client":{"id":"claude:4242/tests","label":"shop","pid":4242,"pidStart":0}}
```

| `op` | Does |
|---|---|
| `status` | Holder, running steps, queue |
| `watch` | Like `status`, then again after every change |
| `acquire` | Waits up to `wait` seconds for the phone and keeps it between commands |
| `run` | Like `acquire`, then holds the phone for as long as the connection is open |
| `release` | Gives the phone or the place in the queue back |
| `takeover`, `handback` | The human takes the phone; every step pauses and every timer stands still |
| `evict` | Takes the phone from its holder |
| `stop` | Ends the service |

Replies carry an `event`: `ok`, `granted`, `busy`, `paused`, `resumed`, `revoked` or `error`. `busy` always means that nothing ran.

| Rule | Default |
|---|---|
| Order | First come, first served |
| Holder idle, others waiting | 120 s |
| Holder idle, nobody waiting | 10 min |
| Holder busy, others waiting | 20 min after the first of them arrived |
| One step | 10 min |
| Pause after a touch on the phone | 30 s after the last one |
| Place in the queue without a connected client | 3 min |

An agent is identified by its process and an optional name (`--as`). Names are never guessed: without one, a call belongs to the main session.
