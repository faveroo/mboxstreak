# MboxStreak

Detect sustained mailbox pressure in selected BEAM processes. An application's polling loop enrolls worker PIDs under stable labels. A sample returns `Raised`, `Cleared` or `Lost` transitions and the next watch value. The library reads only the mailbox length.

This is for maintainers who know which workers matter and want to keep the evidence on their own node. It addresses a common diagnostic question: did a worker briefly receive a burst, or has its backlog stayed high over several observations? Recon and Observer support interactive investigation, and OTP provides runtime threshold tracing. MboxStreak offers a bounded labelled watch, consecutive observations and explicit process replacement for an application-owned loop. [Operator discussion](https://elixirforum.com/t/is-erlang-process-info-pid-message-queue-len-a-heavy-operation/20358) · [OTP tracing](https://www.erlang.org/doc/apps/kernel/trace.html)

## Install and run

Use Gleam 1.19.2 with the Erlang target and OTP 29.1.2. Add the following dependency to the consumer's existing `[dependencies]` table:

```toml
mboxstreak = { git = "https://github.com/faveroo/mboxstreak.git", ref = "v0.1.0" }
```

Commit your application's `manifest.toml` to lock the resolved revision. The [GitHub release](https://github.com/faveroo/mboxstreak/releases/tag/v0.1.0) also carries the verified Hex-format source archive. The runnable example builds as a separate consumer:

```sh
git clone --branch v0.1.0 https://github.com/faveroo/mboxstreak.git
cd mboxstreak/examples/consumer
gleam run
```

The example queues two jobs, observes `worker raised`, consumes them and observes `worker cleared`.

## Integrate into a poller

```gleam
import gleam/erlang/process
import mboxstreak
import mboxstreak/policy

pub fn watch_writer(pid: process.Pid) -> Result(mboxstreak.Watch, mboxstreak.BindingError) {
  let assert Ok(settings) = policy.new(
    low: 20, high: 100, raise_after: 3, clear_after: 2,
    interval_ms: 1000, max_gap_ms: 3000,
  )
  mboxstreak.add(mboxstreak.new(settings), "writer", pid)
}
```

On each tick call `let #(next_watch, events) = mboxstreak.sample(watch)`. Retain `next_watch` as the poller's state. Schedule the next tick after handling the result. An existing OTP-supervised poller can own the watch. `snapshot(next_watch)` reads the latest counts and statuses without probing any PID again. The Erlang FFI calls local `process_info/2` for `message_queue_len`. The transition logic and all enrollment rules are implemented in Gleam.

| Setting or operation | Contract |
| --- | --- |
| Low / high | `0 <= low < high`. High starts a pressure streak; low starts a recovery streak. Values between thresholds interrupt partial evidence. |
| Raise / clear counts | Each is 1–64 consecutive eligible observations. Duplicate alerts are suppressed. |
| Interval / maximum gap | Interval 10–3,600,000 ms. Maximum gap at least the interval and at most 86,400,000 ms. Long gaps break partial streaks. An active alarm persists until recovery or death. |
| Clock | `sample` uses monotonic time. `sample_at` accepts one consistent caller-owned monotonic millisecond clock. Early, repeated and backward timestamps skip the poll. |
| Enrollment | At most 128 unique local PIDs and labels. A label is 1–64 ASCII bytes from letters, numbers, dot, dash and underscore. |
| Replacement / removal | Call `replace` when a supervised worker gets a new PID. Rebinding clears the old observations. `remove` is idempotent. |
| Target death | The next eligible poll emits one `Lost` with absent depth. A dead binding occupies its slot until replaced or removed. |

## Deploy and operate

Package the library with the application's usual BEAM release. It needs no service, database, ports, credentials, environment variables or external exporter. Keep one owning process per watch. On owner restart, reconstruct its enrollment from your application's trusted worker registry. Independent copies keep independent histories. Updating the library follows the consuming application's release procedure.

Sampling can miss short spikes. Counts measure queued messages and say nothing about payload size or unfinished work outside the mailbox. Inspections are sequential and runtime scheduling can affect the duration of a sweep. Keep the poller away from a latency-sensitive request path. Select thresholds using your workload. The watch keeps only the last count and bounded episode state.

See [design and threat model](docs/design.md), [test evidence](docs/validation.md), [research](docs/discovery.md), [roadmap](ROADMAP.md) and [contributing](CONTRIBUTING.md). Apache-2.0 permits embedding and redistribution and includes a patent grant. The locked Gleam runtime and test packages are Apache-2.0.
