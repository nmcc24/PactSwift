# PR #28 at dcca0a3: trying to reproduce the 3-CPU hosted runner on the Mac

dcca0a3 (the head of hosted run 2), Xcode 27.2, iOS 27.1 simulator (iPhone Duo), M1 Pro (10 CPUs: 8 performance +
2 efficiency). Build: `build-for-testing` with warnings as errors (see `pr28-dcca0a3.md`). No source changes.

## Result: not reproduced

Under CPU load the Mac's full run got 2 to 3 times slower, not 30 times. Every run passed. CompletionRunTests stayed
at about 3.2 s against its 1-minute limit.

| | Swift Testing run (299 tests) | CompletionRunTests suite | lateDoneIsIgnored | missingDoneTimesOut | booleanLiteral |
|---|---|---|---|---|---|
| Hosted run 2 (3-CPU VM) | 104.5 s | 82.5 s, failed | 80.2 s, failed | 79.6 s, failed (elapsed 9.79 s) | 12.6 s |
| Mac, no load (`pr28-dcca0a3.md`) | about 3.2 s | | | | |
| Mac, 7 hogs (5 runs below) | 5.4 to 6.7 s | 3.16 to 3.29 s | 3.13 to 3.19 s | 1.16 to 1.70 s | 0.09 to 0.17 s |
| Mac, 20 hogs (1 run) | 11.0 s | 3.14 s | 3.13 s | 1.32 s | 0.08 s |
| Mac, 40 hogs (1 run) | 9.6 s | 3.19 s | 3.18 s | 1.45 s | 0.06 s |
| Mac, 7 hogs + cooperative pool of 1 thread (1 run) | 5.7 s | 3.66 s | 3.63 s | 1.70 s | 0.57 s |

## Method, and how well it approximates a 3-CPU VM

- **CPU hogs (used for the baseline).**
  - **Setup:** 7 `yes > /dev/null` processes at default priority, started 2 s before the runs and killed after them.
    The load average reached 17.9.
  - **Intent:** to leave the simulator about 3 of the 10 CPUs.
  - **Limits:** macOS can't pin processes to cores, and without root the hogs can't be given a higher priority. The
    scheduler shares the CPUs between all runnable threads, so when the test process has many runnable threads it
    gets more than 3 CPUs' worth. That's why I also probed 20 and 40 hogs. Hogs don't change what the simulator
    reports either: the simulator still sees 10 CPUs, so Swift's cooperative pool stays 10 wide, where the VM's was
    3 wide.
- **Cooperative pool width.** `TEST_RUNNER_LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` limits the test process's Swift
  concurrency pool to 1 thread, which is narrower than the VM's 3. It was combined with the 7 hogs for one run. It
  slowed pure tests (`booleanLiteral` 0.57 s) but not the server suites.
- **Not used:**
  - `-parallel-testing-worker-count` only sets how many test-runner clones xcodebuild starts. These bundles run with
    "Parallelization disabled; test execution driven by the test process", and Swift Testing's parallelism happens
    inside one process, so it doesn't apply.
  - `taskpolicy` would have to be applied to the test process. That process is launched by the simulator's
    launchd, not by xcodebuild, so I can't set a policy on it at launch.

## Baseline: full simulator scheme, 5 runs with 7 hogs

| Run | Result | Passed | Failed | Testing elapsed | Swift Testing run | Runtime warnings |
|---|---|---|---|---|---|---|
| 1 | passed | 344 | 0 | 13.3 s | 5.35 s | 0 |
| 2 | passed | 344 | 0 | 9.4 s | 5.54 s | 0 |
| 3 | passed | 344 | 0 | 10.4 s | 6.09 s | 0 |
| 4 | passed | 344 | 0 | 10.2 s | 6.30 s | 0 |
| 5 | passed | 344 | 0 | 10.9 s | 6.73 s | 0 |

Slowest suites and tests, range across the 5 runs, with their limits:

| Suite or test | Time | Limit |
|---|---|---|
| Suite "Core round trip" | 5.35 to 6.72 s | none |
| eachRowRoundTripsThroughTheCore ×78 | 5.03 to 6.21 s | none |
| Suite "Golden regression" | 4.32 to 5.09 s | 5 min |
| matchesTheGoldenInteraction ×131 | 4.28 to 5.07 s | 5 min |
| Suite ParallelRunTests | 3.38 to 4.16 s | 2 min per test |
| Suite PactContract (run 4) | 3.50 s | none |
| Suite CompletionRunTests | 3.16 to 3.29 s | 1 min |
| lateDoneIsIgnored | 3.13 to 3.19 s (3 s of it is the test's own `asyncAfter`) | 1 min |

No suite came near a limit: the closest was CompletionRunTests at 3.3 s of 60 s.

## What the hosted run had that this doesn't

From `pr28-run2-lateDone.md`:
- **Pure tests were slow, not just core-heavy ones.** On the VM, tests that do no I/O took 6 to 18 s. Here they take
  under 0.6 s in every configuration. That points at the VM as a whole being slow, not at a shortage of CPUs alone.
- **The VM was slow before any test ran.** It took 84 s from forking the test process to its first test (bootstrap
  finished 2.5 min after the worker was received), and it had booted 7 minutes earlier. A cold VM's disk and
  caches, plus diagnosticd and spindump, can't be reproduced by loading a warm Mac's CPUs.

So CPU contention on a warm Mac doesn't reproduce the 30× slowdown. To test fixes against it, they will need to run
on the hosted runner itself, or against a measured slowdown such as an artificial delay injected into the core
calls, which is a different experiment.
