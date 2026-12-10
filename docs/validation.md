# Release validation

## Environment

Local validation on 2026-12-09 used Windows 11 build 26300, a Core i5-13450HX with 16 logical processors, about 7.7 GiB usable RAM, Gleam 1.19.2 and Erlang/OTP 29.1.2. The benchmarks limit the VM to two schedulers. GitHub Actions re-runs the validation on Ubuntu 24.04; exact figures vary with the worker.

## Correctness

Gleeunit ran 10 tests. The property test checks all 729 length-six traces over low, intermediate and high depths against a separate transition oracle. Integration tests use real BEAM processes, killed workers, re-enrollment, queued work, selective draining, eight concurrent owners and all 128 slots. A static remote PID verifies local-only enrollment. The clean-install check extracts the exported Hex tarball into an isolated application, resolves its dependencies and verifies raised and cleared output.

OTP Cover reported 76/76 covered executable lines across the public watch and pure episode rules, with a further 5/5 in the Erlang boundary. The critical-line gate is 85%. Line coverage does not measure every branch.

## Measurements

Run `gleam build` and `escript scripts/bench.escript`. Each workload uses 128 local workers, 20 warmup sweeps and 500 measured sweeps. Workers are idle or hold 64 undrained messages each. Synthetic monotonic timestamps make every sweep eligible. Output reports CPU across the VM and the flat watch size including shared terms counted in full. Worker heaps, VM baseline and scheduler delays between real ticks are outside that size.

The local run measured p95 102 µs for both workloads and a flat watch of 18,560 bytes. Aggregate throughput was 7.13 million idle and 6.34 million backlogged observations/s. Several individual calls and CPU deltas fell below the Windows timer resolution. Zero readings cannot establish a zero CPU or initialization cost. Use the Linux job for finer-grained measurements.

On Ubuntu 24.04, the same benchmark measured median 10 µs and p95 11 µs per 128-process sweep for both workloads. Mean VM CPU was 0.010 ms/sweep. The backlogged workload measured 13.27 million target observations/s. Empty-watch creation rounded to 0 µs in the warm VM. These figures meet the measured budgets for the synthetic workloads. [Linux job](https://github.com/faveroo/mboxstreak/actions/runs/48444282118/job/148803706616)

These are first-release baselines. See the budgets and recovery expectations in [the design](design.md).

## Security and remaining work

The build and formatting checks passed locally. The Hex release API reported zero published advisories and no retirements for all three locked packages at audit time. All archive SHA-256 values matched the manifest and Hex release metadata. Source review covered input bounds, privacy, lifecycle, external calls and CI permissions.

Gitleaks 8.30.1 found zero matches in the initial local Git history. CI repeats this check. The audit used the [OWASP threat-modeling guide](https://cheatsheetseries.owasp.org/cheatsheets/Threat_Modeling_Cheat_Sheet.html) and [GitHub workflow security guidance](https://docs.github.com/en/actions/reference/security/secure-use).

The watch has no durable state. Its owner must re-register PIDs after restart and select thresholds using production observations. The package distribution uses a Git tag and a GitHub-hosted Hex archive. Hex registry publication and workload-specific adapters remain future work.
