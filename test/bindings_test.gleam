import gleam/erlang/process.{type Pid}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import mboxstreak.{
  CapacityReached, Event, InvalidLabel, LabelInUse, PidInUse, Reading, RemotePid,
  UnknownLabel,
}
import mboxstreak/policy.{Cleared, Gone, Lost, Pressured, Quiet, Raised}

@external(erlang, "fixture", "worker")
fn worker() -> Pid

@external(erlang, "fixture", "stop")
fn stop(pid: Pid) -> Nil

@external(erlang, "fixture", "enqueue")
fn enqueue(pid: Pid, count: Int) -> Nil

@external(erlang, "fixture", "drain")
fn drain(pid: Pid) -> Nil

@external(erlang, "fixture", "remote_pid")
fn remote_pid() -> Pid

fn watch() {
  let assert Ok(p) = policy.new(1, 3, 2, 2, 10, 30)
  mboxstreak.new(p)
}

pub fn enrollment_and_removal_test() {
  let pid = worker()
  let idle = worker()
  let w = watch()
  list.each(
    ["", "bad label", "bad\nline", "é", string.repeat("a", 65)],
    fn(label) {
      let assert Error(InvalidLabel) = mboxstreak.add(w, label, pid)
    },
  )
  let assert Error(RemotePid) = mboxstreak.add(w, "remote", remote_pid())
  let assert Ok(a) = mboxstreak.add(w, "Main.worker-1_2", pid)
  let assert Error(LabelInUse) = mboxstreak.add(a, "Main.worker-1_2", idle)
  let assert Error(PidInUse) = mboxstreak.add(a, "alias", pid)
  let assert Error(UnknownLabel) = mboxstreak.replace(a, "unknown", idle)
  let assert Error(PidInUse) = mboxstreak.replace(a, "Main.worker-1_2", pid)
  let assert Ok(b) = mboxstreak.add(a, "idle", idle)
  let assert Ok(c) =
    mboxstreak.replace(mboxstreak.remove(b, "idle"), "Main.worker-1_2", idle)
  assert mboxstreak.snapshot(c) == [Reading("Main.worker-1_2", Quiet, None)]
  assert mboxstreak.remove(c, "missing") == c
  assert mboxstreak.snapshot(mboxstreak.remove(c, "Main.worker-1_2")) == []
  stop(pid)
  stop(idle)
}

pub fn real_queue_gap_and_recovery_test() {
  let pid = worker()
  let assert Ok(w) = mboxstreak.add(watch(), "inbox", pid)
  enqueue(pid, 5)
  let assert #(a, []) = mboxstreak.sample_at(w, -100)
  assert mboxstreak.sample_at(a, -91) == #(a, [])
  assert mboxstreak.sample_at(a, -101) == #(a, [])
  let assert #(b, []) = mboxstreak.sample_at(a, -60)
  let assert #(c, [Event("inbox", Raised, Some(5))]) =
    mboxstreak.sample_at(b, -50)
  assert mboxstreak.snapshot(c) == [Reading("inbox", Pressured, Some(5))]
  drain(pid)
  let assert #(d, []) = mboxstreak.sample_at(c, -40)
  let assert #(e, []) = mboxstreak.sample_at(d, 0)
  let assert #(f, [Event("inbox", Cleared, Some(0))]) =
    mboxstreak.sample_at(e, 30)
  let assert #(_, []) = mboxstreak.sample_at(f, 40)
  stop(pid)
}

pub fn death_and_replacement_test() {
  let pid = worker()
  let idle = worker()
  let assert Ok(a) = mboxstreak.add(watch(), "original", pid)
  let assert Ok(a) = mboxstreak.add(a, "other", idle)
  enqueue(pid, 4)
  let assert #(b, []) = mboxstreak.sample_at(a, 0)
  let assert #(c, [Event("original", Raised, Some(4))]) =
    mboxstreak.sample_at(b, 10)
  stop(pid)
  let assert #(d, [Event("original", Lost, None)]) = mboxstreak.sample_at(c, 20)
  let assert #(e, []) = mboxstreak.sample_at(d, 30)
  let assert [_, Reading("original", Gone, None)] = mboxstreak.snapshot(e)
  let next = worker()
  let assert Ok(f) = mboxstreak.replace(e, "original", next)
  enqueue(next, 3)
  let assert #(g, []) = mboxstreak.sample_at(f, 40)
  let assert #(_, [Event("original", Raised, Some(3))]) =
    mboxstreak.sample_at(g, 50)
  stop(next)
  stop(idle)
}

pub fn bounded_target_registry_test() {
  let pids =
    list.repeat(Nil, times: mboxstreak.max_targets)
    |> list.map(fn(_) { worker() })
  let #(_, w) =
    list.fold(pids, #(0, watch()), fn(acc, pid) {
      let assert Ok(next) =
        mboxstreak.add(acc.1, "w" <> int.to_string(acc.0), pid)
      #(acc.0 + 1, next)
    })
  let assert Error(CapacityReached) = mboxstreak.add(w, "extra", process.self())
  let #(sampled, events) = mboxstreak.sample(w)
  assert events == []
  assert list.length(mboxstreak.snapshot(sampled)) == 128
  list.each(pids, stop)
}

pub fn concurrent_independent_owners_test() {
  let target = worker()
  enqueue(target, 4)
  let assert Ok(w) = mboxstreak.add(watch(), "queue", target)
  let done = process.new_subject()
  list.each(list.repeat(Nil, times: 8), fn(_) {
    process.spawn_unlinked(fn() {
      let #(first, _) = mboxstreak.sample_at(w, 0)
      let #(_, events) = mboxstreak.sample_at(first, 10)
      process.send(done, events)
    })
  })
  list.each(list.repeat(Nil, times: 8), fn(_) {
    let assert Ok([Event("queue", Raised, Some(4))]) =
      process.receive(done, 2000)
  })
  stop(target)
}
