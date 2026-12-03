# PR 9 Mac check: `feat/provider-verification-rebased` at `f6193a4`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2. Fresh fetch, no local patches. The 8 commits sit on `origin/main` at `08b7025`. `git diff 4c33e9c f6193a4` is byte-identical to `local-ci/pr9-known-issue-run-line.patch` (from `local-ci/pr9-mac-4c33e9c`).

| Check | Result |
|---|---|
| `python3 -I Scripts/test-simulator-test-report` | **Pass**: 45 tests OK, including `test_49`. |
| Each commit builds with warnings as errors: `git rebase --exec 'swift build --build-tests' origin/main` | **Pass**: all 8 build (`c087501`, `5142847`, `851f5dc`, `3ff8286`, `a9b5b4d`, `58d8004`, `343ee8b`, `f6193a4`). |
| iOS 27.2 simulator (iPhone 18 Pro): CI's `build-for-testing` / `test-without-building` with `PactSwift-Package`, then `Scripts/simulator-test-report --expect-target` for PactFFITests, PactSwiftTests and PactSwiftVerifierTests | **Pass**, exit 0: 500 passed, 0 failed. PactFFITests 48, PactSwiftTests 360 ("with 4 known issues"), PactSwiftVerifierTests 87. All three targets ran, 0 relaunches (`pr9-mac-logs/ios-27.2/report.txt`). |
