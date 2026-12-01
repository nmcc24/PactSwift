# PR #28 at 09e7adf: core queue at .default QoS

fix/core-executor 09e7adf (`PactCoreActor.queue` at `.default`). Xcode 27.2, iOS 27.1 simulator (iPhone Duo), M1 Pro,
macOS 27.2.1, no load.

## Build

`xcodebuild build-for-testing` with `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES`: succeeded,
**0 compiler warnings**. The only two "warning:" lines in the log are appintentsmetadataprocessor notices
("Metadata extraction skipped, no AppIntents.framework dependency found"), which are tool output, not diagnostics.

## Simulator, full scheme, 5 runs

| Run | Result | Passed | Failed | Testing elapsed | TPC warning in log | Runtime warning in xcresult |
|---|---|---|---|---|---|---|
| 1 | passed | 344 | 0 | 10.0 s | 0 | 0 |
| 2 | passed | 344 | 0 | 6.9 s | 0 | 0 |
| 3 | passed | 344 | 0 | 6.8 s | 0 | 0 |
| 4 | passed | 344 | 0 | 6.8 s | 0 | 0 |
| 5 | passed | 344 | 0 | 7.2 s | 0 | 0 |

- No Thread Performance Checker or priority-inversion warning in any log or result bundle.
- **No diagnostics collection:** the host log shows no `simctl` process started from the first run to the last, so
  xcodebuild no longer runs `simctl diagnose` after the test process exits. Run 1 is the first launch after the build.
- For comparison (from `pr28-tail.md`): c8288d6 took 18.4 to 22.8 s with the warning recorded; main 57f81bf about 6.4 s.

## macOS

`swift test -Xswiftc -warnings-as-errors`: passed. Swift Testing ran 299 tests in 37 suites (3.26 s) and 42 tests in
1 suite (0.35 s); XCTest ran 4 tests with 0 failures. 23.5 s real time, build included. No warnings.
