# Mailbox sampling design

## Operator and contract

A BEAM application's existing supervised poller owns a fixed set of labelled local PIDs. It needs a small stream of episode boundaries to distinguish an isolated spike, persistent backlog, recovery and target death. A poll reads counts, returns transitions and updates immutable state. The application owns scheduling and decides where results go.

| Requirement | Release acceptance |
| --- | --- |
| Detect sustained backlog | Emit one Raised event after the required number of consecutive observations at or above the high threshold. |
| Avoid flapping | Emit Cleared only after the configured consecutive observations at or below the low threshold. Values between thresholds break a pending streak. |
| Recognize discontinuities | Short-interval polls leave evidence unchanged. A sampling gap resets counters. Death emits Lost once, and replacing a PID starts a new history. |
| Limit data and work | Maximum 128 targets. Each sample reads only message_queue_len for registered local PIDs and emits at most one transition per target. |
| Support embedding | Public typed library, executable integration example, Git dependency installation and an exportable Hex package. |

## Data flow

```mermaid
flowchart LR
  P[Application-owned poller] --> S[Bounded watch set]
  S --> R[Local process_info]
  R --> M[Per-label episode state]
  M --> O[Returned transitions and snapshot]
  O --> P
```

The immutable state has one entry per label. A single owner retains the newest watch value. Concurrent callers with independent values have independent histories. A replacement PID is a new identity even if its label is reused. Runtime process introspection reads only queue length and can observe death between operations.

## ADR 1 · Pull delivery and one owner

Accepted. A supervised application already has a place to run periodic diagnostics. A library with no timer, exporter, spawned sampler or subscription mailbox places control over interval and backpressure with that owner. Recovery after owner restart requires re-enrolment. Avoid high-frequency request-path sampling. A VM trace session or Recon remains appropriate for whole-node diagnosis.

## ADR 2 · Hysteresis plus bounded evidence

Accepted. Two thresholds and an observation count in each direction distinguish transient activity from persistent pressure. Use BEAM monotonic milliseconds and drop partial streaks across unacceptable gaps. Retain an already active alarm through a gap until recovery or death is observed. Never infer recovery from a dead process. Each entry retains a bounded counter and last depth, without time series or payload history.

## Threat model

| Asset / boundary | Agent and abuse scenario | Impact | Control and residual risk |
| --- | --- | --- | --- |
| Mailbox payloads in the VM | Diagnostics accidentally inspect or log messages | Disclosure | Only process_info(Pid, message_queue_len) is called. There is no exporter. Callers control any persistence. |
| Poller's CPU and memory | Unbounded registrations or aggressive sampling | Load during an incident | Cap entries at 128, bound labels and policy values, enforce a minimum interval. External code can still create many watches. |
| Process identity | Worker dies, supervisor replaces PID, or remote PID is supplied | False recovery or distributed traffic | Locality check, explicit Lost and replacement semantics. Applications must refresh PID bindings. |
| Alert evidence | Overlapping polls with stale immutable state or a long pause | Duplicate or delayed alerts | Single-owner contract, monotonic timestamps, maximum gap and deterministic transitions. Extremely short spikes can be missed. |
| Package supply chain | Compromised dependencies/build | Unsafe code inside application | Minimal runtime dependencies, lockfile checksums, versioned builds and read-only CI; application and runtime are trusted. |

## Performance budgets and recovery

On a development host, target p95 under 25 ms for sampling 128 local idle PIDs. Target at least 5,120 target observations/s, less than 8 MiB retained watch state, and under 25 ms CPU per 128-target sweep. Initialization of one empty watch should take under 5 ms in a warm VM. On-disk state is zero; evaluate concurrent independent pollers in tests. A dead PID should be reported at the next eligible poll. A supervised owner can reconstruct its watch from application configuration. Benchmarks do not set a hard latency bound on BEAM process introspection.
