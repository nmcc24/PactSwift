# PR 9 Mac check: `feat/provider-verification-rebased` at `3636fc9`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2. Fresh fetch, no local patches. The 8 commits sit on `origin/main` at `9b9e999`. Apart from hunk offsets, `git diff origin/main 3636fc9` matches `git diff 9d15f19 7aa5cae` outside `CHANGELOG.md` and `Tests/MIGRATION-MAP.md`; the one context change is in `build.yml`, where main's new release-build step now follows PR 9's device step. Logs are in `local-ci/pr9-mac-logs/`, with local paths replaced by `$CHECKOUT`/`$TMP`.

| Check | Result |
|---|---|
| Each commit builds with warnings as errors: `git rebase --exec 'swift build --build-tests' origin/main` | **Pass**: all 8 build (`bc09564`, `4958199`, `a2cf956`, `a844d79`, `66fd7ff`, `bfdcaf9`, `eb27e2f`, `3636fc9`). |
| `swift test`, full suite, under `set -euo pipefail`, with an absolute `PACTSWIFT_GOLDEN_OUTPUT` as CI sets it | **Pass**, exit 0. PactSwiftVerifierTests 87 in 9 suites; PactSwiftTests 397 in 46 suites (passed, 4 known issues); PactFFITests 59 in 3 suites. 131 golden files written. |
| iOS 27.2 simulator (iPhone 18 Pro): CI's `build-for-testing` / `test-without-building` with `PactSwift-Package`, then `Scripts/simulator-test-report --expect-target` for PactFFITests, PactSwiftTests and PactSwiftVerifierTests | **Pass**, exit 0: 546 passed, 0 failed. PactFFITests 57, PactSwiftTests 397 ("with 4 known issues"), PactSwiftVerifierTests 87. All three targets ran, 0 relaunches. |
| `Scripts/check-unsafe` | **Pass**. Word search `git grep -nwE 'unsafe\|@unchecked' -- '*.swift' ':!Sources/PactFFI/**'`: 0 matches. |
| `check-compile-failures`, `check-upcoming-features`, `test-release`, `check-action-pins` (17 actions pinned) | **All pass**. |
| `python3 -I` `test-simulator-test-report` (45 OK), `test-pact-diff` (44 OK); `py_compile` of the five Python scripts as the lint job runs it | **All pass**. |
| New: "🧪 Test the client package", debug and release, `--disable-testable-imports -Xswiftc -warnings-as-errors` | **Pass**: 2 tests in each configuration. |
| New: `Scripts/check-parallel-processes swift` | **Pass**: 100 of 100 interactions in every pact file over the three sessions; 17 processes, at most 10 writing at once. It requires the clone's directory to be named PactSwift, so I ran it in a worktree named that. |
| "📲 Build for testing on an iOS device" (PR 9's step) | **Pass**: the verifier bundle links no IOKit (`device-otool.txt`). |
| New: "🏗 Build in release for the iOS simulator", "📲 Build the client package for an iOS device" | **Both pass**. |
| "🔎 Compare the pact files with the 1.x golden files" (macOS and iOS outputs above) | **Pass**: on each platform 131 files, 179 differences, all explained, 0 problems. |
| `Scripts/check-api-breaks`, as CI runs it | **Pass, skipped**, exit 0: no `v2*` tag locally or on `origin`, so the comparison didn't run. |
