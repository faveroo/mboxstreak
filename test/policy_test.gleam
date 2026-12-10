import gleam/list
import mboxstreak/policy.{
  Changed, Cleared, Depth, Gone, InvalidCadence, InvalidStreak,
  InvalidThresholds, Lost, Missing, Pressured, Quiet, Raised, Unchanged,
}

fn config() {
  let assert Ok(p) = policy.new(2, 5, 2, 2, 10, 30)
  p
}

pub fn invalid_policy_test() {
  list.each([#(-1, 5), #(5, 5), #(6, 5)], fn(pair) {
    let assert Error(InvalidThresholds) =
      policy.new(pair.0, pair.1, 1, 1, 10, 20)
  })
  list.each([#(0, 1), #(1, 0), #(65, 1), #(1, 65)], fn(pair) {
    let assert Error(InvalidStreak) = policy.new(2, 5, pair.0, pair.1, 10, 20)
  })
  list.each(
    [#(9, 50), #(20, 19), #(3_600_001, 3_600_002), #(10, 86_400_001)],
    fn(pair) {
      let assert Error(InvalidCadence) = policy.new(2, 5, 1, 1, pair.0, pair.1)
    },
  )
  let assert Ok(_) = policy.new(0, 1, 64, 64, 10, 10)
}

pub fn hysteresis_and_transition_deduplication_test() {
  let p = config()
  let assert Unchanged(a) = policy.advance(p, policy.initial(), Depth(5))
  let assert Unchanged(b) = policy.advance(p, a, Depth(4))
  let assert Unchanged(c) = policy.advance(p, b, Depth(6))
  let assert Changed(d, Raised) = policy.advance(p, c, Depth(5))
  assert policy.status(d) == Pressured
  let assert Unchanged(e) = policy.advance(p, d, Depth(50))
  let assert Unchanged(f) = policy.advance(p, e, Depth(2))
  let assert Unchanged(g) = policy.advance(p, f, Depth(3))
  let assert Unchanged(h) = policy.advance(p, g, Depth(0))
  let assert Changed(i, Cleared) = policy.advance(p, h, Depth(2))
  assert policy.status(i) == Quiet
}

pub fn missing_is_terminal_test() {
  let p = config()
  let assert Changed(gone, Lost) = policy.advance(p, policy.initial(), Missing)
  assert policy.status(gone) == Gone
  assert policy.advance(p, gone, Missing) == Unchanged(gone)
  assert policy.advance(p, gone, Depth(100)) == Unchanged(gone)
}

pub fn evidence_discontinuity_test() {
  let p = config()
  let assert Unchanged(a) = policy.advance(p, policy.initial(), Depth(5))
  let assert Unchanged(_) = policy.advance(p, policy.break_streak(a), Depth(5))
  assert policy.interval_ms(p) == 10
  assert policy.max_gap_ms(p) == 30
}
