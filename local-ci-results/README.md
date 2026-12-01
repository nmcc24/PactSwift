# CoreRoundTripTests on the iOS simulator: local reproduction attempt for PR #26 at ca02725

CI job 142600194400 (run 46635326940, head ca02725, iOS 27.2 simulator on the hosted runner) failed only in
`CoreRoundTripTests.eachRowRoundTripsThroughTheCore(row:kind:)`. Its log lists the test name with no argument and no
message (`ci-job-142600194400-excerpt.txt`), and the workflow does not upload the result bundle, so the failing row
and the issue text are not recoverable from that run.

Local runs on a Mac (Xcode 27.2, Swift 6.4.2, pact-ffi 0.5.13, iOS 27.1 simulator, the only runtime installed;
time zone GMT, i.e. UTC like the hosted runners):

| What | Commit | Runs | Result |
|---|---|---|---|
| Simulator, `-only-testing:PactSwiftTests/CoreRoundTripTests` | ca02725 | 20 | 20 passed |
| Simulator, full suite with `TEST_RUNNER_PACTSWIFT_GOLDEN_OUTPUT` | ca02725 | 3 | 3 passed (338 tests each) |
| Simulator, `-only-testing:PactSwiftTests/CoreRoundTripTests` | origin/main e543976 | 20 | 20 passed |
| macOS, `swift test --filter CoreRoundTripTests` (the system-source rows draw new random examples each run) | ca02725 | 300 | 300 passed |

No failing argument or message could be captured: the failure did not reproduce in 343 local runs, on PR #26 or on
main. PR #26 does not touch `CoreRoundTripTests.swift` or `Support/CoreRoundTrip.swift`.

What the evidence points to: the CI simulator test step took 376 s from "Testing started" to the end, against
about 30 s for the full simulator run here. Each round trip starts mock servers and waits up to 30 s
(`timeoutInterval = 30`) per request, so a slow or overloaded hosted simulator is the most likely cause, not a
value-dependent bug (300 macOS runs with random examples found none). This is a hypothesis, not proven.

To get the real cause next time: upload the `.xcresult` as an artifact when the simulator step fails, and print
the failures with `xcrun xcresulttool get test-results summary` in that step, so the failing row and its message
appear in the log.
