//// Pure rules governing the evidence needed to open and close an episode.

pub opaque type Policy {
  Policy(
    low: Int,
    high: Int,
    raise_after: Int,
    clear_after: Int,
    interval_ms: Int,
    max_gap_ms: Int,
  )
}

pub type ConfigError {
  InvalidThresholds
  InvalidStreak
  InvalidCadence
}

/// Choose inclusive thresholds, consecutive observations and admissible sample spacing.
pub fn new(
  low low: Int,
  high high: Int,
  raise_after raise_after: Int,
  clear_after clear_after: Int,
  interval_ms interval_ms: Int,
  max_gap_ms max_gap_ms: Int,
) -> Result(Policy, ConfigError) {
  case Nil {
    _ if low < 0 || high <= low -> Error(InvalidThresholds)
    _
      if raise_after < 1
      || raise_after > 64
      || clear_after < 1
      || clear_after > 64
    -> Error(InvalidStreak)
    _
      if interval_ms < 10
      || interval_ms > 3_600_000
      || max_gap_ms < interval_ms
      || max_gap_ms > 86_400_000
    -> Error(InvalidCadence)
    _ ->
      Ok(Policy(low, high, raise_after, clear_after, interval_ms, max_gap_ms))
  }
}

/// Minimum milliseconds between eligible observations.
pub fn interval_ms(policy: Policy) -> Int {
  policy.interval_ms
}

/// Maximum spacing for two samples to be considered consecutive.
pub fn max_gap_ms(policy: Policy) -> Int {
  policy.max_gap_ms
}

/// Current observed state of one PID.
pub type Status {
  Quiet
  Pressured
  Gone
}

/// A transition observed for a single PID.
pub type Change {
  Raised
  Cleared
  Lost
}

pub opaque type Episode {
  Episode(status: Status, streak: Int)
}

pub fn initial() -> Episode {
  Episode(Quiet, 0)
}

pub fn status(episode: Episode) -> Status {
  episode.status
}

/// Break partial evidence while retaining the established status.
pub fn break_streak(episode: Episode) -> Episode {
  Episode(..episode, streak: 0)
}

/// A queue length read from OTP, or the absence of the local process.
pub type Observation {
  Depth(Int)
  Missing
}

pub type Step {
  Unchanged(Episode)
  Changed(Episode, Change)
}

/// Advance one episode. A gone PID remains terminal until explicitly replaced.
pub fn advance(
  policy: Policy,
  episode: Episode,
  observation: Observation,
) -> Step {
  let Episode(status:, streak:) = episode
  case status, observation {
    Gone, _ -> Unchanged(episode)
    _, Missing -> Changed(Episode(Gone, 0), Lost)
    Quiet, Depth(n) if n >= policy.high -> {
      case streak + 1 >= policy.raise_after {
        True -> Changed(Episode(Pressured, 0), Raised)
        False -> Unchanged(Episode(Quiet, streak + 1))
      }
    }
    Pressured, Depth(n) if n >= 0 && n <= policy.low -> {
      case streak + 1 >= policy.clear_after {
        True -> Changed(Episode(Quiet, 0), Cleared)
        False -> Unchanged(Episode(Pressured, streak + 1))
      }
    }
    _, _ -> Unchanged(break_streak(episode))
  }
}
