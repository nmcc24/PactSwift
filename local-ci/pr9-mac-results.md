# PR 9 Mac check: `feat/provider-verification-rebased` at `7aa5cae`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2. Fresh fetch, no local patches. The 8 commits sit on `origin/main` at `9d15f19`. Logs are in `local-ci/pr9-mac-logs/`, with local paths replaced by `$CHECKOUT`/`$TMP`.

| Check | Result |
|---|---|
| Each commit builds with warnings as errors: `git rebase --exec 'swift build --build-tests' origin/main` | **Pass**: all 8 build (`c3b237c`, `2593d8f`, `0f09853`, `94460ec`, `ca48865`, `9d9b42b`, `d4c0614`, `7aa5cae`). |
| `swift test`, full suite, under `set -euo pipefail` | **Pass**, exit 0. PactSwiftVerifierTests 87/87, PactSwiftTests 379 in 45 suites (passed, 4 known issues), PactFFITests 59 in 3 suites. |
| iOS 27.2 simulator (iPhone 18 Pro): CI's `build-for-testing` / `test-without-building` with `PactSwift-Package`, then `Scripts/simulator-test-report --expect-target` for PactFFITests, PactSwiftTests and PactSwiftVerifierTests | **Pass**, exit 0: 528 passed, 0 failed. PactFFITests 57, PactSwiftTests 379 ("with 4 known issues"), PactSwiftVerifierTests 87. All three targets ran, 0 relaunches. |
| `Scripts/check-unsafe` | **Pass**. Word search `git grep -nwE 'unsafe\|@unchecked' -- '*.swift' ':!Sources/PactFFI/**'`: 0 matches. |
| `Scripts/check-compile-failures`, `Scripts/check-upcoming-features`, `Scripts/test-release` | **All pass**. |
| `python3 -I Scripts/test-simulator-test-report` | **Pass**: 45 tests OK. |
| `Scripts/check-api-breaks`, as CI runs it (15-minute limit) | **Pass, skipped**, exit 0: "No v2.* tag in this commit's history: the API check starts with the first 2.0.0 beta." No `v2*` tag exists locally or on `origin`, so the comparison itself didn't run. |
