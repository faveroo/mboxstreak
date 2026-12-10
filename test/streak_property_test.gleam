import gleam/list
import mboxstreak/policy.{Changed, Cleared, Depth, Raised, Unchanged}

fn traces(size: Int) -> List(List(Int)) {
  case size {
    0 -> [[]]
    _ ->
      list.flat_map(traces(size - 1), fn(t) { [[0, ..t], [2, ..t], [5, ..t]] })
  }
}

// An independent two-sample oracle checks every length-six trace over low, middle, high.
pub fn exhaustive_episode_boundaries_test() {
  let assert Ok(p) = policy.new(0, 5, 2, 2, 10, 30)
  list.each(traces(6), fn(trace) {
    let _ =
      list.fold(trace, #(False, -1, policy.initial()), fn(acc, depth) {
        let #(active, previous, episode) = acc
        let step = policy.advance(p, episode, Depth(depth))
        case active, previous, depth {
          False, 5, 5 -> {
            let assert Changed(next, Raised) = step
            #(True, depth, next)
          }
          True, 0, 0 -> {
            let assert Changed(next, Cleared) = step
            #(False, depth, next)
          }
          _, _, _ -> {
            let assert Unchanged(next) = step
            #(active, depth, next)
          }
        }
      })
  })
}
