# PR #28 hosted run 2: lateDoneIsIgnored on the iOS simulator

Run 46732218788, attempt 4, job 142992117471 (🍎 Build and test), head dcca0a3. Artifact `simulator-tests-xcresult`
(id 15540466719), read with xcresulttool from Xcode 27.2 on the Mac. Extracted only; nothing was re-run.

Files next to this one:
- `pr28-run2-xctest-spindump.txt`: the full spindump section of the test process (xctest pid 4597, 10,611 lines,
  every thread's stack). The spindump Xcode attached covers the whole simulator host (828 processes, 11.7 MB); only
  the test process is kept.
- `pr28-run2-test-output.txt`: the test process's full stdout/stderr (`StandardOutputAndStandardError.txt` from the
  bundle's diagnostics), covering both launches.

## Short version

- **The runner was very slow, and everything in the process was slow with it.**
  - The machine is a VirtualMac2,1 with 3 CPUs and 7 GB.
  - Swift Testing ran 299 tests in **104.5 s**; the Mac runs them in 3.2 s.
  - Pure value tests that do no I/O took 6 to 13 s each. Examples: `PactValueTests/booleanLiteral` 12.6 s,
    `noBodyGivesNil` 7.3 s, `timeoutMessageNamesTheSeconds` 18.6 s.
  - Tests that start a mock server took 60 to 98 s.
- **lateDoneIsIgnored failed on Swift Testing's own 1-minute suite limit.** The suite is
  `@Suite(.timeLimit(.minutes(1)))`. The test took 80.2 s in-process, and so did its neighbours:
  - `doneTwiceIsHarmless` and `doneFromACallbackThreadPasses` 79.7 s, `nonSendableCapture` 79.6 s;
  - `everyRunEndingRemovesTheServer` 79.1 s, `missingDoneTimesOut` 79.6 s;
  - most MockService server tests 60 to 62 s.

  lateDone is not the slowest test; it is in the one suite with a 1-minute limit.
- **A second failure is missing from the result bundle.** `CompletionRunTests/missingDoneTimesOut()` failed in the
  process with `Expectation failed: elapsed < .seconds(5)`: elapsed was **9.79 s** for a 0.5 s timeout. xcodebuild
  printed it under "Failing tests". The xcresult summary lists only lateDoneIsIgnored, so CI's summary said "328
  passed, 1 failed".
- **15 tests have no result in the xcresult, but they passed in the process.** After the allowance fired, xcodebuild
  recorded no further results from the first launch. Its relaunch ran "Selected tests" with 0 XCTest tests and 7
  Swift Testing tests. The 15:
  - missingDoneTimesOut, twoHundredParallelRunsMerge, theContractHoldsEveryInteraction,
    matchesTheGoldenInteraction, eachRowRoundTripsThroughTheCore, successfulGETRequestOverHTTPS;
  - failedRunDoesNotLeakIntoTheNextRun, failedFirstResetStillResets, plainMultiValueQuery, plainTextBody,
    resetOnFirstWriteIntoAMissingDirectory, resetOnFirstWriteReplacesThenMerges, mergingTheSameInteractionTwice,
    differentInteractionReusingADescriptionThrows, stringValuesInHeaderQueryAndPath.

  The process's own run finished: "Test run with 299 tests in 37 suites failed after 104.469 seconds with 2 issues".
- **No runtime issues.** There is no Thread Performance Checker, priority-inversion or other runtime warning in the
  summary, the test output, the session logs or the diagnostics.

## Machine and timeline

From the spindump header and the bundle's diagnostics:
- **Host:** VirtualMac2,1, 3 active CPUs, 7 GB, macOS 27.0.1 (26A434), booted 436 s before the spindump.
- **Simulator:** iPhone 18 Pro Max, iOS 27.2 (24B8117).

| UTC | Event |
|---|---|
| 21:07:26.7 | xcodebuild writes the result bundle (testing starts) |
| 21:07:56 | scheduler receives the worker |
| 21:09:07.8 | xctest pid 4597 forked |
| 21:10:25 | worker "finished bootstrapping" (scheduling.log) |
| 21:10:31.9 | XCTest "All tests" starts (4 XCTest tests, 1.3 s) |
| ~21:10:33 | Swift Testing run starts; every CompletionRunTests test starts at once (stdout lines 128 to 148) |
| 21:11:30.05 | xcodebuild *receives* the start of missingDoneTimesOut and lateDoneIsIgnored, so event delivery lagged about a minute |
| 21:11:59.9 | "IDE notified of test timeout: lateDoneIsIgnored() exceeded execution time allowance of 1 minute" |
| ~21:11:54 to 21:12:04 | lateDone ends in-process: "Time limit was exceeded: 60.000 seconds", "failed after 80.178 seconds" |
| 21:12:05.4 | xcodebuild requests a spindump; it runs 21:12:05.78 to 21:12:10.76 |
| 21:12:05.4 | xcodebuild records missingDoneTimesOut as `failed duration:73.66` and lateDoneIsIgnored as `passed duration:74.15` (sic) |
| ~21:12:18 | the process's Swift Testing run ends after 104.5 s |
| 21:13:28.2 | spindump retrieved (11.7 MB); test operation failure, code 13 "Test exceeded execution time allowance of 1 minute" |
| 21:13:29 | PactSwiftTests relaunched as pid 8150 ("Restarting after unexpected exit, crash, or test timeout") |
| 21:13:37 | relaunch runs 0 XCTest tests and 7 Swift Testing tests in 1.8 s, none slow |
| 21:13:40 | PactFFITests runs (CoreExecutorTests etc., 2.3 s) |
| 21:16:49 | "532.225 elapsed -- Testing started completed" |

The action log's per-test start times, such as "lateDoneIsIgnored 243.43 s after start", are the times xcodebuild
received the events, not when the tests ran. The xctest process took 84 s from fork to its first test.

## lateDoneIsIgnored

- **Test:** `Tests/PactSwiftTests/Deprecated/CompletionRunTests.swift:151`, in `@Suite(.timeLimit(.minutes(1)))`.
  It calls `completionRun([getUser], timeout: 0.2)`, whose body calls `done()` from
  `DispatchQueue.global().asyncAfter(deadline: .now() + 3)`. It expects a `CompletionTimeout` body error, then waits
  for the late `done()` to arrive.
- **Activities in the xcresult:** one activity, "Test exceeded execution time allowance of 1 minute"
  (associated with the failure, startTime 1796159608.189 = 21:13:28.2, the time xcodebuild received the spindump). It
  has one attachment, `2026-12-01 211205 +0000-Spindump_0_97F0D52C-E21D-4BAD-BEC4-EDF928C86177.txt` (11,743,555
  bytes, `keepAlways`).
- **No other attachments.** There is no console log (`xcresulttool get log --type console`: "No console log
  available"), and no runtime warnings.
- **Test output:**

```
135:◇ Test missingDoneTimesOut() started.
138:◇ Test lateDoneIsIgnored() started.
905:✘ Test missingDoneTimesOut() recorded an issue at CompletionRunTests.swift:124:7: Expectation failed: elapsed < .seconds(5)
906:↳ elapsed < .seconds(5) → false
907:↳   elapsed → 9.794629833999998 seconds
963:✘ Test lateDoneIsIgnored() recorded an issue at CompletionRunTests.swift:151:4: Time limit was exceeded: 60.000 seconds
971:✘ Test missingDoneTimesOut() failed after 79.649 seconds with 1 issue.
979:✘ Test lateDoneIsIgnored() failed after 80.178 seconds with 1 issue.
981:✘ Suite CompletionRunTests failed after 82.518 seconds with 2 issues.
```

- **Its frames in the spindump:** none. At 21:12:05, 92 s into the run and after lateDone's own failure, no thread
  of the test process has a CompletionRunTests frame. Its task was suspended or already finished. The spindump came
  too late to show what lateDone waited on.

## Every CompletionRunTests test (first launch, in-process durations)

All 15 started together at the start of the Swift Testing run, about 21:10:33 (stdout lines 84 and 128 to 148, in
this order). nonSendableCapture appears twice because two tests in different suites share that name.

| Test | Result | In-process duration | xcresult duration |
|---|---|---|---|
| timeoutMessageNamesTheSeconds (no server) | passed | 18.569 s | 12.34 s |
| invalidTimeoutIsRejected(argument:) ×5 (no server) | passed | 18.486 s | 12.34 s |
| mainActorTestFunctionIsNotBlocked | passed | 18.724 s | 12.52 s |
| baseURLIsSchemeHostAndPort(transport:) ×2 | passed | 18.726 s | 12.75 s |
| throwingTestFunctionIsABodyError | passed | 18.643 s | 12.52 s |
| doneBeforeReturningWithoutTheRequestFailsVerification | passed | 18.643 s | 12.67 s |
| cancellationEndsTheWait | passed | 18.727 s | 12.76 s |
| mismatchIsVerificationFailed | passed | 19.733 s | 13.67 s |
| nonSendableCapture (the other suite's) | passed | 20.992 s | n/a |
| **missingDoneTimesOut** | **failed** (elapsed 9.79 s, limit 5 s) | 79.649 s | missing |
| **lateDoneIsIgnored** | **failed** (time limit 60 s) | 80.178 s | 60 s (allowance) |
| nonSendableCapture | passed | 79.627 s | 72.99 s |
| doneTwiceIsHarmless | passed | 79.711 s | 73.08 s |
| doneFromACallbackThreadPasses | passed | 79.712 s | 73.00 s |
| suite CompletionRunTests | failed, 2 issues | 82.518 s | |

The xcresult durations are xcodebuild's start-to-finish times between receiving the events. They differ from the
in-process durations by up to 6 s.

## What overlapped

The Swift Testing run started every suite at once, so every Swift Testing test in PactSwiftTests overlapped
lateDone. These were running for the whole of lateDone's 80 s, by in-process durations (full list in
`pr28-run2-test-output.txt`, lines 840 to 1323):

- **ParallelRunTests:** twoHundredParallelRunsMerge 94.5 s; suite 99.4 s.
- **Golden regression:** matchesTheGoldenInteraction ×131 94.8 s, oneOfIntegerMatchesItsTextAsAString 76.2 s,
  regexExampleNotMatchingItsPattern 62.6 s; suite 99.8 s.
- **Date format evidence:** rowMatchesTheProbe ×207 96.4 s.
- **Core round trip:** eachRowRoundTripsThroughTheCore ×78 98.2 s; suite 103.8 s.
- **PactContract** suite 97.8 s. **MockService** suite 81.8 s (server tests 60 to 62 s). **AsyncMockService** 81.2 s.
- **CoreExecutorRunTests:** everyRunEndingRemovesTheServer ×4 79.1 s.
- **Reset and merge tests:** failedRunDoesNotLeakIntoTheNextRun 80.5 s, plainMultiValueQuery 89.0 s,
  mergingTheSameInteractionTwice 90.3 s, stringValuesInHeaderQueryAndPath 92.2 s.

In the relaunch, the same core-heavy tests were fast: twoHundredParallelRunsResetOnce 1.46 s,
acceptedFormatsRoundTrip ×20 0.81 s, providerStateGeneratorSurvivesInBody 0.68 s.

## The spindump of the test process

Taken 21:12:05.78 to 21:12:10.76 (297 samples, 10 ms), at the end of the first run.

- **System CPU:** 14.9 s used across 3 CPUs in 4.98 s, so the host was saturated. The heaviest processes: spindump
  6.04 s, xctest 2.42 s, kernel_task 2.18 s, diagnosticd 1.27 s + 0.77 s, apsd 0.35 s.
- **xctest:** 42 threads, 37 idle work-queue threads omitted. Notes:
  - "Workqueue exceeded cooperative thread limit for 33 samples (more swift tasks runnable than allowed to run
    concurrently)"
  - "Workqueue exceeded active constrained thread limit for 174 samples (more dispatch items runnable than allowed
    to run concurrently)"
- **The core queue** (`pactswift.pact-core`, default QoS) appears on several threads. Its samples with a test frame,
  by test:

  | Test | Samples |
  |---|---|
  | ParallelRunTests (twoHundredParallelRunsMerge's `PactFileWriter.write` -> `pactffi_write_pact_file` -> `pact_models::write_pact` -> `with_blocking_write_lock`, reading and re-serialising the growing shared pact file) | 108 |
  | GoldenRegressionTests | 24 |
  | CoreRoundTripTests | 16 |
  | CoreSmokeTests | 5 |
  | DateFormatEvidenceTests | 4 |
  | PactContractTests | 1 |

  In all, about 158 of 297 samples.
- **tokio:** three `tokio-rt-worker` threads, mostly idle (0.05 to 0.065 s CPU each).
- **CFNetwork:** about 60 short-lived `com.apple.CFNetwork.Connection` queues, i.e. requests from the server tests.

Header and the busiest core-queue thread (the full stacks are in `pr28-run2-xctest-spindump.txt`):

```
Process:          xctest [4597]
UUID:             FDC5F782-8EAE-37E0-9C0B-1BD7013462A8
Path:             /Applications/Xcode_27.2.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/Library/Xcode/Agents/xctest
Codesigning ID:   com.apple.xctest
Shared Cache:     None
Architecture:     arm64
Parent:           launchd_sim [4321]
Responsible:      launchd_sim [4321]
UID:              501
Sudden Term:      Tracked
Memory Limit:     0MB
Jetsam Priority:  180
Footprint:        49.49 MB
Time Since Fork:  178s
Num samples:      297 (1-297)
CPU Time:         2.416s
Num threads:      42
Note:             37 idle work queue threads omitted
Note:             Workqueue exceeded cooperative thread limit for 33 samples (more swift tasks runnable than allowed to run concurrently)
Note:             Workqueue exceeded active constrained thread limit for 174 samples (more dispatch items runnable than allowed to run concurrently)

...
  Thread 0x50f9    Swift Task UNKNOWN    DispatchQueue "pactswift.pact-core"(184),"com.apple.root.default-qos.cooperative"(15)    108 samples (25-138 with gaps of 6)    priority 25-46 (base 31)    cpu time 0.163s
  <Swift Task not seen for 24 samples, DispatchQueue "pactswift.pact-core"(184), thread QoS default (requested default, workloop servicer override default), process sudden termination clean, jetsam priority 180 (requested 180, assertion 0), process memory limi
  97   ??? [0x1c15350e9] 25-121
    95   partial apply for closure #2 in closure #1 in runAll(_:) + 1 (<compiler-generated> in PactSwiftTests + 1037909) [0x10b985655] 25-119
      95   closure #2 in closure #1 in runAll(_:) + 1 (ParallelRunTests.swift:31 in PactSwiftTests + 1019141) [0x10b980d05] 25-119
        95   runOne(_:_:) + 1 (ParallelRunTests.swift:12 in PactSwiftTests + 1012821) [0x10b97f455] 25-119
          95   Pact.run<A>(_:isolation:_:) + 1 (Pact.swift:52 in PactSwiftTests + 3408345) [0x10bbc81d9] 25-119
            73   Pact.run<A>(_:isolation:_:) + 1 (Pact.swift:85 in PactSwiftTests + 3413637) [0x10bbc9685] 25-97
              73   Pact.serve<A>(_:_:isolation:_:) + 1 (Pact.swift:125 in PactSwiftTests + 3424633) [0x10bbcc179] 25-97
                73   PactFileWriter.write(port:directory:consumer:provider:interactions:) + 188 (PactFileWriter.swift:38,39 in PactSwiftTests + 3449896) [0x10bbd2428] 25-97
                  19   PactFileRegistry.write(port:directory:consumer:provider:mode:interactions:) + 3484 (PactFileWriter.swift:107,25 in PactSwiftTests + 3453808) [0x10bbd3370] 25-43
                    19   static RunningServer.writePact(port:to:overwrite:) + 236 (MockServerHandle.swift:55,27 in PactSwiftTests + 3106844) [0x10bb7e81c] 25-43
                      19   withCString<A>(_:argument:_:) + 312 (CString.swift:16,16 in PactSwiftTests + 3039988) [0x10bb6e2f4] 25-43
                        19   String.withCString<A, B>(_:) + 1340 (<compiler-generated> in PactSwiftTests + 3042284) [0x10bb6ebec] 25-43
                          19   partial apply for thunk for @callee_guaranteed (@unowned UnsafePointer<Int8>) -> (@out A, @error @owned FFIError) + 44 (<compiler-generated> in PactSwiftTests + 3040928) [0x10bb6e6a0] 25-43
                            19   thunk for @callee_guaranteed (@unowned UnsafePointer<Int8>) -> (@out A, @error @owned FFIError) + 36 (<compiler-generated> in PactSwiftTests + 3040708) [0x10bb6e5c4] 25-43
                              19   partial apply for closure #1 in static RunningServer.writePact(port:to:overwrite:) + 36 (<compiler-generated> in PactSwiftTests + 3127812) [0x10bb83a04] 25-43
                                19   closure #1 in static RunningServer.writePact(port:to:overwrite:) + 104 (MockServerHandle.swift:56,14 in PactSwiftTests + 3108356) [0x10bb7ee04] 25-43
                                  19   pactffi_write_pact_file + 1064 (PactSwiftTests + 4359988) [0x10bcb0734] 25-43
                                    19   _RINvMNtCs3emlk9Zeu4d_16pact_mock_server14server_managerNtB3_13ServerManager24find_mock_server_by_portINtNtCs1Lmjoz2K8yp_4core6result6ResultuNtB5_16WritePactFileErrEEB5_ + 140 (PactSwiftTests + 4664220) [0x10bcfab9c] 25
                                      19   _RNCNCNvNtCs8D3qkCzOujO_8pact_ffi11mock_server23pactffi_write_pact_file0s_0B7_ + 204 (PactSwiftTests + 3851796) [0x10bc34614] 25-43
                                        19   _RNvMs6_NtCs3emlk9Zeu4d_16pact_mock_server11mock_serverNtB5_10MockServer10write_pact + 784 (PactSwiftTests + 4925780) [0x10bd3a954] 25-43
                                          19   _RNvNtCsxDCVnMarPS_11pact_models4pact10write_pact + 232 (PactSwiftTests + 10040936) [0x10c21b668] 25-43
                                            19   _RINvNtCsxDCVnMarPS_11pact_models10file_utils24with_blocking_write_lockuEB4_ + 556 (PactSwiftTests + 9744636) [0x10c1d30fc] 25-43
```

## What this suggests (not verified)

- **lateDone timed out because the whole process ran about 30 times slower than on the Mac** (104.5 s against
  3.2 s). Pure tests took 6 to 18 s, and every test that touches the core took 60 to 100 s, past the 1-minute limit
  of CompletionRunTests. Its sibling missingDoneTimesOut also failed, on its 5 s elapsed bound.
- **Two contributors are visible:**
  - a 3-CPU runner whose cooperative and constrained thread pools were both oversubscribed;
  - one serial core queue shared by every test that touches the core, which at the spindump was busy mostly with
    twoHundredParallelRunsMerge's file merges.

  How much each contributes isn't measurable from this bundle. The spindump came 92 s into the run, after
  CompletionRunTests had finished.
- **The result bundle under-reports.** One of the two in-process failures and 15 passing tests are missing, because
  xcodebuild stopped recording after the allowance fired. CI's "328 passed, 1 failed" comes from that bundle.
