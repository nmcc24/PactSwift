# PR 9 Mac check: `feat/provider-verification-rebased` at `1722f0b`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2 arm64. Fresh fetch of the branch, with no local patches. The 8 commits sit on `origin/main` at `789dfb9`.

| Check | Result |
|---|---|
| Each commit builds with warnings as errors: `git rebase --exec 'swift build --build-tests' origin/main` on a throwaway branch | **Pass**: all 8 build (`a027834`, `ee5737a`, `1370825`, `0f4abc4`, `bf9277a`, `ed3ebed`, `250bfb4`, `1722f0b`). |
| `swift test`, full suite at the head, under `set -euo pipefail` | **Pass**, exit 0. PactSwiftVerifierTests 87/87, PactSwiftTests 341/341 (up from 303 with main's new tests), PactFFITests 49/49 (`pr9-mac-logs/swift-test-full.log`). |
| iOS 27.2 simulator (iPhone 18 Pro, runtime 24B114): CI's `build-for-testing` / `test-without-building` with `PactSwift-Package`, then `Scripts/simulator-test-report` with `--expect-target` for PactFFITests, PactSwiftTests and PactSwiftVerifierTests | **Pass**: 480 passed, 0 failed. PactFFITests 48, PactSwiftTests 341, PactSwiftVerifierTests 87. All three targets ran, 0 relaunches, 3.3 s to first test (`pr9-mac-logs/ios-27.2/report.txt`). |
| `Scripts/check-unsafe` | Pass. Also `git grep -nwE 'unsafe\|@unchecked'` outside `Sources/PactFFI`: 0 matches, which covers the gap in the script's `\b` pattern on macOS. |
| `Scripts/check-compile-failures` | Pass, including `VerifierExecuteOffTheExecutor`. |
| `Scripts/check-upcoming-features` | Pass. |
| `Scripts/test-release` | Pass ("all tests passed"). |

Nothing failed, so there is no patch.
