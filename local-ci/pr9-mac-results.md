# PR 9 Mac check: `feat/provider-verification-rebased` at `4c33e9c`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2 arm64. Fresh fetch of the branch, with no local patches. The 8 commits sit on `origin/main` at `08b7025`.

| Check | Result |
|---|---|
| Each commit builds with warnings as errors: `git rebase --exec 'swift build --build-tests' origin/main` | **Pass**: all 8 build (`c087501`, `5142847`, `851f5dc`, `3ff8286`, `a9b5b4d`, `58d8004`, `32260a8`, `4c33e9c`). |
| `swift test`, full suite, `set -euo pipefail` | **Pass**, exit 0. PactSwiftVerifierTests 87/87, PactSwiftTests 360/360 (main added 19, with **4 known issues** from `BodyErrorTests`' `withKnownIssue`), PactFFITests 49/49. |
| `check-unsafe`, `check-compile-failures`, `check-upcoming-features`, `test-release` | All pass. A word check for `unsafe`/`@unchecked` outside `Sources/PactFFI` also finds 0. |
| iOS 27.2 simulator (iPhone 18 Pro), CI flow with `PactSwift-Package` | `build-for-testing` and `test-without-building` pass: **500 passed, 0 failed**. |
| `Scripts/simulator-test-report --expect-target` × 3 | **Fails, exit 1**: "the test output holds no Swift Testing run line for test target PactSwiftTests (was it left out of the scheme?)". PactSwiftTests did run (`run-lines.txt`). The report misreads its run line. |

## The failure: a run that passed with known issues has another glyph

Since main's `08b7025`, PactSwiftTests has 4 known issues (`BodyErrorTests`, `withKnownIssue`). Swift Testing then ends that target's run with a different glyph and a suffix:

```
━ Test run with 360 tests in 43 suites passed after 3.606 seconds with 4 known issues.      (simulator: U+2501)
􀢂  Test run with 360 tests in 43 suites passed after 2.310 seconds with 4 known issues.     (macOS: SF Symbol U+100882)
```

`RUN` in `Scripts/simulator-test-report` only accepts the pass and fail glyphs (`[{PASS}{FAIL}]`), so this line doesn't match. PR 9's `--expect-target` gate (commit `32260a8`) then reports the target as missing. Without `--expect-target` (main's CI today), the same misread only drops that target from the printed run lines. So main's CI stays green, and the job fails only with PR 9's gate.

Fix: `local-ci/pr9-known-issue-run-line.patch`, against `4c33e9c`, touching only `Scripts/`. It belongs in `32260a8` as a `fixup!`.
- `KNOWN = "━\U00100882"` is added to `RUN`'s glyph class.
- An optional `with (?P<known>\d+) known issues?` group is read and printed in the run summary.
- New self-test `test_49_a_run_that_passed_with_known_issues_counts_as_run` covers both glyphs with `--expect-target`.

Checked:
- `test-simulator-test-report`: 45 tests OK with the patch. Without the script change, the new test fails for both glyphs with "no run line for PactSwiftTests".
- I reran the report on the same iOS result bundle with the patch: **exit 0**, "Expected test targets: PactFFITests, PactSwiftTests, PactSwiftVerifierTests (all ran)", and "PactSwiftTests … 360 tests in 43 suites passed after 3.606 s with 4 known issues" (`ios-27.2/report-patched.txt`).
- CI's macOS `swift test` gate (`grep -Eq 'Test run with [1-9][0-9]* tests? .*passed'`) has no glyph in its pattern, so it isn't affected.
