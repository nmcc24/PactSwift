# PR #28: simulator reproduction and A/B at c8288d6

B = fix/core-executor c8288d6 (with the fixups). A = main 57f81bf (#27 merged, no fix).
Mac: MacBookPro18,3, Apple M1 Pro, 10 logical CPUs. Xcode 27.2, Swift 6.4.2.
Simulator: iPhone Duo, iOS 27.1, the only iOS 17+ runtime installed here (no 27.2).

Each side was built once with `xcodebuild build-for-testing -scheme PactSwift ... SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
GCC_TREAT_WARNINGS_AS_ERRORS=YES` (0 warnings on both), then ran the full simulator suite with `xcodebuild
test-without-building`, as CI does, so ParallelRunTests runs alongside. There were 20 runs with no load, then 20 with
9 `yes > /dev/null` hogs (all cores but one), killed afterwards. B ran first, then A. Counts come from
`xcrun xcresulttool get test-results summary`.

| Side | Condition | Failed runs | Tests per run | Run time (min / median / max) |
|---|---|---|---|---|
| B c8288d6 | normal | 0 of 20 | 326 passed | 18 / 21 / 27 s |
| B c8288d6 | saturated, 9 hogs | 0 of 20 | 326 passed | 25 / 27 / 31 s |
| A 57f81bf | normal | 0 of 20 | 320 passed | 7 / 8 / 8 s |
| A 57f81bf | saturated, 9 hogs | 0 of 20 | 320 passed | 10 / 12 / 12 s |

**No failures on either side, so there are no failing assertion messages to report.** `missingDoneTimesOut` and
`CoreRoundTripTests` passed in all 80 runs. The hosted failures did not reproduce on this M1 Pro, even with 9 cores
saturated. That matches the earlier runs at 83ba65c: 40 runs of `-only-testing:PactSwiftTests/CompletionRunTests` (20
normal, 20 with 10 hogs) and a partial A/B (7 runs per side with 10 hogs) all passed.

Load notes: a Time Machine backup (`backupd`, about 50 % of one core) was running on the Mac during the session. The
load average read 70 just after the runs, from the hogs and the simulator.

Observation: B takes about 2.6 times as long as A per full suite (21 s against 8 s with no load, 27 s against 12 s
saturated), and runs 6 more tests. B's added tests account for part of that; how much comes from serialising core
calls on one queue was not measured.

`pr28-c8288d6-runs.txt` has every run: status, seconds, and passed, failed and skipped counts.
