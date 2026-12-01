# PR #28: where the extra simulator suite time goes

A = main 57f81bf, B = fix/core-executor c8288d6. iOS 27.1 simulator (iPhone Duo), Xcode 27.2, M1 Pro, no load.

## Short answer: (d), something else

B's tests are not much slower. The extra time is a **wait of about 10.5 s in the simulator test harness after the test
process has already exited**. It happens on B whenever a PactSwiftTests suite that starts a mock server through
`Pact.run` is in the run, and never on A. It is not (a) cleanup waits, (b) queue waits behind ParallelRunTests, or (c)
the new tests.

## 1. Where the time is

Run 5 with no load on each side (`xcresulttool get test-results tests`):
- **Swift Testing wall time:** about 3.1 s on B against about 3.0 s on A.
- **Summary test time (finishTime - startTime):** about 21 s on B against 6.4 s on A.
- **Sum of per-test durations:** 35.0 s on B against 17.0 s on A in run 5; 25.8 s against 20.4 s in run 6. The tests
  run in parallel, so this sum is not wall time.
- **Per-test growth:** mostly 0.1 to 0.4 s per test that starts a server. The 15 largest growths in run 5 are 0.34 to
  0.42 s each, among them stringValuesInHeaderQueryAndPath, failedRunDoesNotLeakIntoTheNextRun,
  PactContractTests/theContractHoldsEveryInteraction and ParallelRunTests/twoHundredParallelRunsMerge.
- **Per-suite growth:** MockServiceTests 3.10 -> 7.64 s, PactContractTests 2.38 -> 4.82 s, CompletionRunTests
  4.77 -> 6.15 s, ParallelRunTests 1.21 -> 1.57 s.
- **The 7 new tests total about 1.2 s.** CoreExecutorTests' deinitFallbackFreesServerAndHandle and
  shutdownWaitsForTheCore are 0.39 s each; everyRunEndingRemovesTheServer is 0.16 to 0.23 s.

None of that adds up to 15 s of wall time. The timeline below shows where it goes.

## 2. Core queue timing on B

Measured with local, uncommitted timing around every `@PactCoreActor` entry point Pact.run uses, on one full run.
The wait is from just before the `await` to the start of the isolated function.

| Job on the core queue | Count | Total | Median | p90 | Max |
|---|---|---|---|---|---|
| writePact run time | 580 | 0.75 s | 1.12 ms | 2.68 ms | 3.31 ms |
| shutdown run time | 785 | 0.25 s | 0.21 ms | 0.33 ms | 11.99 ms |
| pactffi_cleanup_mock_server run time | 848 | 0.14 s | 0.06 ms | 0.12 ms | 11.77 ms |
| startServer run time | 501 | 0.08 s | 0.10 ms | 0.25 ms | 6.62 ms |
| mismatches run time | 783 | 0.02 s | 0.02 ms | 0.06 ms | 1.87 ms |
| fallback run time | 63 | 0.02 s | 0.16 ms | 0.25 ms | 7.19 ms |
| allRequestsMatched run time | 772 | 0.01 s | 0.01 ms | 0.02 ms | 0.10 ms |
| startServer queue wait | 501 | 3.76 s | 5.87 ms | 14.78 ms | 41.55 ms |
| shutdown queue wait | 785 | 9.85 s | 7.48 ms | 34.19 ms | 327.44 ms |

- `pactffi_cleanup_mock_server` takes a median of 0.06 ms. It never comes near the 100 ms wait the brief worried about
  (max 11.8 ms).
- The queue is busy for only about 1.1 s in total. Queue waits median 6 to 7 ms (p90 15 to 34 ms, max 327 ms) and add
  up to 13.6 s, but they overlap across parallel tests.
- **Every core call of the run happens between 1.5 s and 7.3 s.** After that there is no core activity, yet the run
  ends at 22.4 s.

## 3. The 10.5 s tail

- **The process exits early.** The simulator log shows the test process exiting with `exit(0)` about 5 s after start
  ("ran for 5078ms"). Then `xcodebuild` reports "Testing started completed" about **10.8 s later**. On A that gap is
  about 0.3 s.
- **Running `-only-testing:PactSwiftTests`:**
  - Swift Testing finishes in 3.1 s on both sides.
  - "Testing started completed" comes at 15.8 s on B against 5.5 s on A.
- **Bisecting by suite on B** (testing elapsed / Swift Testing time):
  - ParallelRunTests: 12.4 / 1.1 s
  - CoreRoundTripTests: 12.4 / 1.1 s
  - PactContractTests: 10.8 / 0.16 s
  - MockServiceTests: 10.6 / 0.09 s
  - CompletionRunTests: 13.8 / 3.1 s
  - CoreExecutorRunTests: 10.7 / 0.09 s
  - **Without a server:** PactValueTests is 1.5 s on B against 1.3 s on A.
- **On A:** MockServiceTests is 1.4 s and CoreRoundTripTests 2.3 s.
- **On macOS** `swift test` B shows no tail: 5.3 to 7.1 s real time, with Swift Testing at 3.2 s.

So any B run that starts a mock server from PactSwiftTests on the simulator pays a fixed wait of about 10.5 s after the
test process exits. The likely cause is that `xcodebuild` waits for a message or pipe close it never gets. That would
fit a resource that outlives the process on the simulator, such as something tied to the core's runtime now being
built on the `PactCoreActor` dispatch thread. This is not confirmed: the harness side was not traced.

Next step to confirm: run one B server suite with `xcodebuild -verbose` or `log stream` on the simulator's
`testmanagerd` around the test process exit, to see what `xcodebuild` is waiting for.
