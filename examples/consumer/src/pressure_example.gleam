import gleam/erlang/process
import gleam/io
import mboxstreak.{Event}
import mboxstreak/policy.{Cleared, Raised}

/// The application controls scheduling and storage of the next Watch value.
pub fn main() -> Nil {
  let assert Ok(policy) =
    policy.new(
      low: 0,
      high: 2,
      raise_after: 2,
      clear_after: 1,
      interval_ms: 10,
      max_gap_ms: 60_000,
    )
  let assert Ok(watch) =
    mboxstreak.add(mboxstreak.new(policy), "worker", process.self())
  let jobs = process.new_subject()
  process.send(jobs, 1)
  process.send(jobs, 2)
  let assert #(first, []) = mboxstreak.sample(watch)
  process.sleep(15)
  let assert #(busy, [Event("worker", Raised, _)]) = mboxstreak.sample(first)
  io.println("worker raised")
  let assert Ok(1) = process.receive(jobs, 1000)
  let assert Ok(2) = process.receive(jobs, 1000)
  process.sleep(15)
  let assert #(_, [Event("worker", Cleared, _)]) = mboxstreak.sample(busy)
  io.println("worker cleared")
}
