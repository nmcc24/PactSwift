# PR #28: what the 10.5 s simulator tail waits for

A = main 57f81bf, B = fix/core-executor c8288d6. iOS 27.1 simulator (iPhone Duo), Xcode 27.2, M1 Pro, no load.
Follows `pr28-slowdown.md`. All probes below were local and uncommitted, and have been reverted.

## Short answer

The tail is **`xcodebuild` collecting simulator diagnostics** (`simctl diagnose`, which runs `log collect --last 2m`)
into the result bundle. It does that because B's runs record a **runtime warning from the Thread Performance
Checker**:

> Thread running at User-initiated quality-of-service class waiting on a lower QoS thread running at Default
> quality-of-service class. Investigate ways to avoid priority inversions

The warning is real. `PactCoreActor`'s queue runs at `.userInitiated`, and `pactffi_cleanup_mock_server` (in
`RunningServer.cleanUp`, `MockServerHandle.swift:113`) blocks that thread until a tokio worker, at default QoS,
confirms the server has stopped. Nothing in the test process, the core's runtime or the harness outlives the process.

## 1. What the harness waits for

`MockServiceTests` on B, `xcodebuild test-without-building -verbose`, with `log stream` in the simulator on
testmanagerd, xctest, launchd_sim, ReportCrash and diagnosticd, plus `log show` on the host:

| Time | Event |
|---|---|
| 15:57:41.635 | xctest logs `[com.apple.runtime-issues:Hang Risk]`, antipattern trigger `dispatch_semaphore_wait` |
| 15:57:41.727 | xctest exits; testmanagerd closes the test session at once (0.001 s) |
| 15:57:41.993 | xcodebuild: test runner finished, suite reported with `failureCount: 1` (all 20 tests passed) |
| 15:57:42.039 | xcodebuild starts `simctl diagnose -l -b --timeout=600 --log-option=--last --log-option=2m --output=<xcresult>/Staging/1_Test/Diagnostics/simctl_diagnostics` |
| 15:57:42 to 53.686 | simctl diagnose runs (sub-runs of `xcodebuild -version -sdk`, `simctl runtime list -v`, `log collect --last 2m`) |
| 15:57:53.691 | xcodebuild: `testRunSessionDidFinish`, then "13.210 elapsed -- Testing started completed" |
| 15:57:54.534 | xcodebuild closes its socket to testmanagerd |

So the simulator side is idle for the whole gap. The wait is on the host, for `simctl diagnose`. A `ps` sampler on a
second run caught the command lines above, with `simctl diagnose` as a child of xcodebuild.

The backtrace the checker prints (in the xcodebuild log) shows the waiting thread in
`std::thread::park_timeout` <- `mpmc Receiver::recv_timeout` <- `pact_mock_server::MockServer::shutdown` <-
`ServerManager::shutdown_mock_server_by_id` <- `pactffi_cleanup_mock_server` <- `RunningServer.cleanUp` <-
`RunningServer.stop` <- `RunningServer.shutdown`, running as a Swift job on the core queue.

## 2. Confirmation

| Run (simulator) | Testing elapsed | Runtime warning in the result |
|---|---|---|
| B, MockServiceTests | 13.2 s | yes |
| B, MockServiceTests, `-collect-test-diagnostics never` | 1.5 s | yes (still recorded) |
| B with the core queue at `.default` QoS, MockServiceTests (3 runs) | 1.36 to 1.39 s | no |
| B, full scheme, clean build (2 runs) | 22.8, 18.4 s | yes (1 and 2) |
| B, full scheme, `-collect-test-diagnostics never` | 7.0 s | not checked |
| B with the core queue at `.default`, full scheme without `coreQueueQoSFloor` (2 runs) | 6.96, 6.98 s | no, 325 passed |
| A, full scheme (from `pr28-slowdown.md`) | about 6.4 s | no |

With the queue at `.default` the full B run matches A. The only test that fails with that change is
`CoreExecutorTests/coreQueueQoSFloor`, which pins `.userInitiated` on purpose.

Which test carries the warning varies with timing: `MockServiceTests/matchersInRequestQuery`,
`CompletionRunXCTests/testMissingDoneThrowsATimeout` and `shutdownFreesServerAndHandle` in these runs. The checker
reports it whenever a cleanup actually has to park, so it isn't tied to one test.

## 3. The two theories from the brief

**Runtime built on the dispatch thread: refuted.** A local variant of B built the core's runtime off the queue (a
mock server started and cleaned up on whichever thread first touched `PactCoreActor.queue`, before the queue
existed). MockServiceTests still took 14.5, 11.1 and 11.0 s, with the warning recorded each time. The tokio workers
run at default QoS whichever thread creates them (`coreWorkersNeverRunBelowDefaultQoS` already pins that), so it
can't change the inversion.

**A, calling the core from a user-initiated `DispatchSerialQueue`: the tail appears only when the call is a Swift
job.** A local probe test on A started a server, sent one request and freed the server from a user-initiated queue,
8 in parallel:

| A probe | Swift Testing time | Testing elapsed | Warning printed | Warning in the result |
|---|---|---|---|---|
| `queue.async { free }`, user-initiated, 20 rounds with a half-open second connection | 17.3 s | 18.6 s | yes | no |
| same, default QoS | 17.6 s | 18.9 s | no | no |
| `queue.async { free }`, user-initiated, 3 rounds, no half-open connection | 2.7 s | 4.0 s | no | no |
| `@ProbeActor func free` (global actor over a user-initiated `DispatchSerialQueue`, B's shape), 3 rounds | 0.1 s | 14.0, 16.8 s | yes | yes |

(The half-open connection makes each cleanup wait out the core's 100 ms shutdown timeout, which is where the 17 s
comes from.)

So the checker fires for plain GCD blocks too, but the issue is attributed to a test, and recorded in the result,
only when the wait happens inside a Swift task's job. B moved every core call into such jobs, so B's warnings reach
the result and trigger the diagnostics collection. On A the same core calls ran on the cooperative pool at the
test's own QoS, with no inversion.

## 4. What this means

- It is not a test slowdown and not a leak. It is xcodebuild's diagnostics collection for a recorded runtime issue.
  On the hosted runners that collection may take longer than the 11 s measured here.
- **It reaches users.** PactSwift runs inside the user's test process. With B, a user's simulator runs under
  xcodebuild would get the same runtime warning and the same diagnostics delay.
- `-collect-test-diagnostics never` in CI would hide the delay but leave the priority inversion, and the warning,
  in place.

Options (not decided here):

1. Run the core queue at `.default`, the QoS of the tokio workers it waits for. No inversion, no warning, and the
   full run matches A. It drops the reason for `coreQueueQoSFloor` (protecting user-initiated callers from waiting
   behind a lower-QoS queue), so that test and the actor's doc comment would change.
2. Keep `.userInitiated` and avoid blocking on the queue for the shutdown wait (for example, hand
   `pactffi_cleanup_mock_server` to a separate default-QoS queue). It's more code, and cleanup ordering against
   `startServer` would need care.
3. Keep `.userInitiated` and turn off diagnostics collection in CI. This leaves the warning for users. Not
   recommended under the zero-warnings rule.
