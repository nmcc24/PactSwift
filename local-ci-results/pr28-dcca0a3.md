# PR #28 squashed candidate dcca0a3

fix/core-executor-squashed dcca0a3: five commits on main ed54e39. `git diff dcca0a3 db6402b` is empty, so its tree is
the same as fix/core-executor db6402b. Xcode 27.2, iOS 27.1 simulator (iPhone Duo), M1 Pro, macOS 27.2.1, no load.

## Every commit builds

`xcodebuild build-for-testing` for the iOS simulator with `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
GCC_TREAT_WARNINGS_AS_ERRORS=YES`, and `swift build --build-tests -Xswiftc -warnings-as-errors` on macOS, at each commit
in order:

| Commit | Subject | iOS simulator | Warnings | macOS | Warnings |
|---|---|---|---|---|---|
| 8796e62 | fix: Run every Pact core call on one serial executor | pass | 0 | pass | 0 |
| 1dfac69 | test: Cover the Pact core executor | pass | 0 | pass | 0 |
| 5a5c753 | test: Check that a timed-out run leaves no server in the core | pass | 0 | pass | 0 |
| 3240866 | docs: Say what stopping the mock server guarantees | pass | 0 | pass | 0 |
| dcca0a3 | test: Report which side stalled when a core round trip fails | pass | 0 | pass | 0 |

The first commit was a clean build; the later ones were incremental builds in the same build directories. The
appintentsmetadataprocessor "Metadata extraction skipped" notices are tool output and aren't counted.

## coreQueueRunsAtDefaultQoS, 30 times each (head)

- **iOS simulator:** 30 separate `xcodebuild test-without-building -only-testing:PactFFITests/CoreExecutorTests/coreQueueRunsAtDefaultQoS()` runs: 30 passed, 0 failed. (`-test-iterations` runs a Swift Testing test once, so each run is its own invocation.)
- **macOS:** 30 runs of `swift test --skip-build --filter CoreExecutorTests/coreQueueRunsAtDefaultQoS`: 30 passed, 0 failed.

## Full runs (head)

| Simulator run | Result | Passed | Failed | Testing elapsed | Runtime warnings in xcresult | TPC lines in log |
|---|---|---|---|---|---|---|
| 1 | passed | 344 | 0 | 7.0 s | 0 | 0 |
| 2 | passed | 344 | 0 | 6.8 s | 0 | 0 |
| 3 | passed | 344 | 0 | 7.0 s | 0 | 0 |

No `simctl` process started during the three runs (host log), so xcodebuild collected no diagnostics.

**macOS:** `swift test -Xswiftc -warnings-as-errors` passed: Swift Testing 299 tests in 37 suites (3.24 s) and 42
tests in 1 suite (0.36 s), XCTest 4 tests with 0 failures. 6.8 s real time. No warnings and no runtime warnings.
