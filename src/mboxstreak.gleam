//// Sample selected local BEAM processes from an application-owned polling loop.

import gleam/erlang/process.{type Pid}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import mboxstreak/policy.{
  type Change, type Episode, type Policy, type Status, Changed, Depth, Gone,
  Missing, Unchanged,
}

pub const max_targets = 128

pub opaque type Watch {
  Watch(policy: Policy, targets: List(Target), last_poll: Option(Int))
}

type Target {
  Target(label: String, pid: Pid, episode: Episode, last_depth: Option(Int))
}

pub type BindingError {
  InvalidLabel
  LabelInUse
  PidInUse
  UnknownLabel
  RemotePid
  CapacityReached
}

pub type Event {
  Event(label: String, change: Change, depth: Option(Int))
}

pub type Reading {
  Reading(label: String, status: Status, depth: Option(Int))
}

@external(erlang, "mboxstreak_runtime", "is_local")
fn is_local(pid: Pid) -> Bool

@external(erlang, "mboxstreak_runtime", "depth")
fn depth(pid: Pid) -> Option(Int)

@external(erlang, "mboxstreak_runtime", "now_ms")
fn now_ms() -> Int

/// Initialize an empty watch. Keep the latest returned value in a single owner.
pub fn new(policy: Policy) -> Watch {
  Watch(policy, [], None)
}

fn valid_label(label: String) -> Bool {
  string.code_unit_size(label) >= 1
  && string.code_unit_size(label) <= 64
  && list.all(string.to_utf_codepoints(label), fn(cp) {
    let n = string.utf_codepoint_to_int(cp)
    { n >= 65 && n <= 90 }
    || { n >= 97 && n <= 122 }
    || { n >= 48 && n <= 57 }
    || n == 95
    || n == 45
    || n == 46
  })
}

fn unused_local_pid(
  targets: List(Target),
  pid: Pid,
) -> Result(Nil, BindingError) {
  case is_local(pid), list.any(targets, fn(t) { t.pid == pid }) {
    False, _ -> Error(RemotePid)
    _, True -> Error(PidInUse)
    True, False -> Ok(Nil)
  }
}

/// Enroll one PID under a unique ASCII label containing letters, digits, dot, dash or underscore.
pub fn add(
  watch: Watch,
  label: String,
  pid: Pid,
) -> Result(Watch, BindingError) {
  case
    valid_label(label),
    list.any(watch.targets, fn(t) { t.label == label }),
    list.length(watch.targets) >= max_targets
  {
    False, _, _ -> Error(InvalidLabel)
    _, True, _ -> Error(LabelInUse)
    _, _, True -> Error(CapacityReached)
    _, _, False -> {
      use _ <- result.try(unused_local_pid(watch.targets, pid))
      Ok(
        Watch(..watch, targets: [
          Target(label, pid, policy.initial(), None),
          ..watch.targets
        ]),
      )
    }
  }
}

/// Bind a known label to a different PID after a supervised worker restarts. Reset its evidence.
pub fn replace(
  watch: Watch,
  label: String,
  pid: Pid,
) -> Result(Watch, BindingError) {
  case list.any(watch.targets, fn(t) { t.label == label }) {
    False -> Error(UnknownLabel)
    True -> {
      use _ <- result.try(unused_local_pid(watch.targets, pid))
      Ok(
        Watch(
          ..watch,
          targets: list.map(watch.targets, fn(t) {
            case t.label == label {
              True -> Target(label, pid, policy.initial(), None)
              False -> t
            }
          }),
        ),
      )
    }
  }
}

/// Remove a binding and its evidence. Removing an absent label is idempotent.
pub fn remove(watch: Watch, label: String) -> Watch {
  Watch(
    ..watch,
    targets: list.filter(watch.targets, fn(t) { t.label != label }),
  )
}

/// Read only cached labels, statuses and optional queue lengths in reverse enrollment order.
pub fn snapshot(watch: Watch) -> List(Reading) {
  list.map(watch.targets, fn(t) {
    Reading(t.label, policy.status(t.episode), t.last_depth)
  })
}

/// Poll with the VM's monotonic clock. A poll before the next eligible time returns no events.
pub fn sample(watch: Watch) -> #(Watch, List(Event)) {
  sample_at(watch, now_ms())
}

/// Use milliseconds from a single caller-owned monotonic clock. Do not mix clock sources.
/// Negative absolute values are valid. Duplicate or backwards timestamps do not create evidence.
pub fn sample_at(watch: Watch, now: Int) -> #(Watch, List(Event)) {
  let Watch(policy:, targets:, last_poll:) = watch
  let interval = policy.interval_ms(policy)
  case last_poll {
    Some(last) if now - last < interval -> #(watch, [])
    _ -> {
      let gap = case last_poll {
        Some(last) -> now - last > policy.max_gap_ms(policy)
        None -> False
      }
      let #(events, targets) =
        list.map_fold(targets, [], fn(events, t) {
          case policy.status(t.episode) {
            Gone -> #(events, t)
            _ -> {
              let reading = depth(t.pid)
              let observation = case reading {
                Some(n) -> Depth(n)
                None -> Missing
              }
              let episode = case gap {
                True -> policy.break_streak(t.episode)
                False -> t.episode
              }
              case policy.advance(policy, episode, observation) {
                Changed(next, change) -> #(
                  [Event(t.label, change, reading), ..events],
                  Target(..t, episode: next, last_depth: reading),
                )
                Unchanged(next) -> #(
                  events,
                  Target(..t, episode: next, last_depth: reading),
                )
              }
            }
          }
        })
      #(Watch(policy, targets, Some(now)), list.reverse(events))
    }
  }
}
