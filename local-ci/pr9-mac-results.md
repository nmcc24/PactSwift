# PR 9 Mac check: draft PR 45, `feat/provider-verification` at `67935dc`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2 arm64. Fresh fetch of the branch, with no local patches. The 8 commits sit on `origin/main` at `c65d89b`. The tree differs from `3688ccd` only in `Tests/PactSwiftVerifierTests/ThreadingTests.swift`, and that change is the same as `local-ci/pr9-rendezvous-fix.patch` (compared line by line).

| Check | Result |
|---|---|
| Each commit builds with warnings as errors: `git rebase --exec 'swift build --build-tests' origin/main` on a throwaway branch | **Pass**: all 8 build (`586db54`, `9ac4c00`, `5643307`, `64d472d`, `4f48ff7`, `f6df060`, `52d0c1a`, `67935dc`). |
| `swift test`, full suite at the head, under `set -euo pipefail` | **Pass**, exit 0. PactSwiftVerifierTests 87/87, PactSwiftTests 303/303, PactFFITests 49/49 (`pr9-mac-logs/swift-test-full.log`). |
| iOS 27.2 simulator (iPhone 18 Pro, runtime 24B114): CI's `build-for-testing` / `test-without-building` with `PactSwift-Package`, then `simulator-test-report` with `--expect-target` for all three targets | **Pass**: 442 passed, 0 failed. PactFFITests 48, PactSwiftTests 303, PactSwiftVerifierTests 87. All three targets ran, 0 relaunches, 7.2 s to first test (`pr9-mac-logs/ios-27.2/report.txt`). |
| Shared-queue mutation (every `VerifierExecutor` uses one `static let shared` serial queue). Warnings-as-errors was off for this run only | **Red as required.** `parallelVerificationsAllPass` fails at `ThreadingTests.swift:136:9`: "Expectation failed: await rendezvous.everyoneArrived — the four verifications did not wait for one another in the provider" (9.2 s). It's the only failing test; PactFFITests passes (`pr9-mac-logs/mutation-Xa.log`, which starts with the mutation's diff). Reverted afterwards. |
