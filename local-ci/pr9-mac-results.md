# PR 9 Mac re-verification: `local-ci/pr9-squashed` at `3688ccd`

Run on 2026-12-02 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2 arm64, core `pact-ffi-0.5.13-1` (pinned release asset, checksum matches). Fresh checkout of `3688ccd`, the 8 commits `0446a3e` … `3688ccd` on `f832eb3`, with no local patches. Logs are in `local-ci/pr9-mac-logs/`, with local paths replaced by `$CHECKOUT`/`$TMP`.

## Summary

| Step | Result |
|---|---|
| 1. Each commit builds (`git rebase --exec 'swift build --build-tests' f832eb3`, warnings are errors via `Package.swift`) | **Pass**: all 8 build (`0446a3e`, `dfbda40`, `7ba107e`, `0485e51`, `728222c`, `055f345`, `6d81f1b`, `3688ccd`). |
| 2. `swift test`, full, under `set -euo pipefail` | **Pass**, exit 0. PactSwiftVerifierTests 87/87, PactSwiftTests 303/303, PactFFITests 49/49. |
| 2b. `swift test --filter PactSwiftVerifierTests` × 5 | **Pass** 5 of 5, 87 tests each, 1.08–1.12 s. |
| 3. `check-unsafe`, `check-compile-failures`, `check-upcoming-features`, `swift build -c release`, `test-simulator-test-report`, `test-pact-diff` | **All pass.** `actionlint` and `shellcheck` aren't installed on this Mac, so I didn't run them (I didn't install anything unasked). The changed workflow and script files are `.github/workflows/build.yml`, `Scripts/simulator-test-report` and `Scripts/test-simulator-test-report`. |
| 4. iOS simulator, **iOS 27.2 runtime** (24B114, iPhone 18 Pro), CI flow with `PactSwift-Package` and `--expect-target` × 3 | **Pass**: 442 passed, 0 failed. PactFFITests 48, PactSwiftTests 303, PactSwiftVerifierTests 87; all three targets ran, 0 relaunches, 6.8 s to first test. |
| 5. The new CI step "📲 Build for testing on an iOS device", run exactly as written in `build.yml` (`bash -eo pipefail`, `RUNNER_TEMP` set) | **Pass**, exit 0. The verifier bundle links SystemConfiguration, Security, UIKit, Network, Foundation and others, with **no IOKit** (`device-otool.txt`). |
| 6. Mutations (section 18 M1–M14, plus Xa and Xb) | 14 of 16 behave as the brief expects. **Xa doesn't turn `parallelVerificationsAllPass` red, because of a bug in the test's `Rendezvous` helper.** The fix is in `local-ci/pr9-rendezvous-fix.patch`; with it, Xa turns the test red. M10 stays green, as the brief allowed. |

## Step 6: mutations

Each mutation was applied to the tree and run with `swift test --filter 'PactFFITests|PactSwiftVerifierTests'` on macOS, then reverted with `git checkout -- .`. Runner: `local-ci/pr9-mac-logs/mutate.py`. Every log starts with the mutation's diff. During mutation runs only, `.treatAllWarnings(as: .error)` was removed from `Package.swift`, so a mutation such as M1 (an unused `enablePending`) is judged by the tests, not by a warning.

| # | Mutation | Must fail | Failed tests | Verdict |
|---|---|---|---|---|
| M1 | `enable_pending` always 0 | brokerSendsTokenSelectorsPendingAndWIP | brokerSendsTokenSelectorsPendingAndWIP | red ✓ |
| M2 | day text with `DateFormatter` `YYYY-MM-dd` | wipDayUsesTheCalendarYear | wipDayUsesTheCalendarYear, brokerWithWIPPacts, exactBrokerPlan, brokerSendsTokenSelectorsPendingAndWIP | red ✓ |
| M3 | `setProviderState(…, body: false)` | stateChangeURL, postsProviderStateChanges | both, plus exactBrokerPlan | red ✓ |
| M4 | coloured output on, and `pactffi_verifier_output(handle, 0)` | outputHasNoEscapeCodes, statusMismatchHasNoEscapeCodes | statusMismatchHasNoEscapeCodes, exactFilePlan, exactBrokerPlan | red ✓ (but outputHasNoEscapeCodes stays green, see M4a) |
| M4a (extra) | only `pactffi_verifier_output(handle, 0)` | — | **none** | gap, see below |
| M4b (extra) | only `.setColouredOutput(true)` | — | exactFilePlan, exactBrokerPlan | red (plan tests only) |
| M5 | `VerifierExecutor` runs on `PactCoreActor.queue`; the `dispatchPrecondition` moved with it (otherwise its precondition would stop every verification) | mockServersRunDuringAVerification | mockServersRunDuringAVerification | red ✓ |
| M6 | drop `.sortedKeys` | jsonString, brokerWithConsumerSelectors, exactBrokerPlan | those three, plus encodingMatchesOneX, fallbackTag | red ✓ |
| M7 | execute code 1 maps to success | failedVerificationThrowsWithTheMismatch, bodyMismatchNamesThePath | both, plus brokerSendsBasicAuth, brokerSendsTokenSelectorsPendingAndWIP, missingPactFileIsListed, slowProviderFailsAtTheRequestTimeout, statusMismatchHasNoEscapeCodes | red ✓ |
| M8 | swap token and username in the broker call | brokerSendsTokenSelectorsPendingAndWIP | that test, plus brokerSendsBasicAuth | red ✓ |
| M9 | omit `setConsumerFilters` | filterConsumers, filtersByConsumer | both, plus exactBrokerPlan | red ✓ |
| M10 | NULL for empty arrays in `withCStringArray` | none expected if the core checks NULL | none; emptyArraysAreAccepted passes | green, as expected: the core accepts NULL (matches spike S9-I) |
| M11 | remove the `Task.isCancelled` check | cancelledBeforeStartThrowsCancelled | cancelledBeforeStartThrowsCancelled | red ✓ |
| M12 | CI simulator scheme back to `PactSwift` | the `--expect-target` gate | `xcodebuild: error: Scheme PactSwift is not currently configured for the test-without-building action` (exit 66). The report names all three targets missing ("no Swift Testing run line for test target … (was it left out of the scheme?)") and "the bundle counts no passed test" | red ✓ |
| M13 | join filters with `\|` without `(?:…)` | filterStates | filterStates, filterDescriptions | red ✓ |
| M14 | `plan()` accepts port 0 | invalidOptionsThrowBeforeTheCore | invalidOptionsThrowBeforeTheCore ("testVerifyProviderReturnsError"), rulePortOutOfRange | red ✓ |
| Xa | every verification shares one serial queue (`static let shared`) | parallelVerificationsAllPass | **none.** The test passed after 8.96 s (the watchdog), and the suite took 11.5 s instead of 1.1 s | **gap: test bug, fix below** |
| Xb | remove the zero-interaction guard (`passed = outcome.code == 0`) | wrongProviderNameFails | wrongProviderNameFails, emptyDirectoryFails, filterThatSelectsNothingFails, invalidStateRegexVerifiesNothing, aRunThatVerifiedNothingDidNotPass, anUnknownErrorEntryDoesNotDiscardTheInteractions | red ✓ |

The first run of Xa and Xb failed in the build system (a CodeSign/copy step and a Libtool step), not in compilation or tests. Both were rerun on a clean tree, and those reruns are the results above (`mutation-Xa.log` and `mutation-Xb.log` in `m2/`).

### Xa: `Rendezvous` lets serial verifications through

`ThreadingTests.Rendezvous.arrive()` sets `everyoneArrived = true` when the count reaches `parties`, whenever that happens. With one shared queue, the first verification waits in the provider until the 8 s watchdog calls `release()`, which opens the gate for good. Verifications 2, 3 and 4 then run one after another and pass straight through, and the 4th still brings the count to 4, setting `everyoneArrived`. So the assertion "the four verifications did not wait for one another" can't fail.

Fix (`local-ci/pr9-rendezvous-fix.patch`, test-only): a `released` flag that `release()` sets, and `everyoneArrived` only when the count is reached before it. Checked:
- with the fix and the unmutated code: `ThreadingTests` passes 3 of 3, with parallelVerificationsAllPass at 0.12–0.15 s;
- with the fix and Xa: **red**: `ThreadingTests.swift:136:9: Expectation failed: await rendezvous.everyoneArrived — the four verifications did not wait for one another in the provider` (8.6 s).

### M4a: ANSI stripping is untested

No test fails when `pactffi_verifier_output(handle, 1)` becomes `(handle, 0)`. Every end-to-end plan sets `setColouredOutput(false)`, so the output never holds an escape code to strip, and `outputHasNoEscapeCodes` builds its own plan with colour off too. Stripping is a second guard behind colour-off, so nothing is wrong today, but nothing proves the guard works. Suggestion: a PactFFITests case like `outputHasNoEscapeCodes` with `.setColouredOutput(true)`. It would fail under M4a, provided the core colours the consumer and provider names as that test's comment says.

## Other notes

- `Scripts/check-unsafe` still uses `\bunsafe\b` with `git grep -E`, which never matches on macOS (see the fb6ea41 results). CI runs it on Ubuntu, so the gate holds there. On this tree, `git grep -nwE 'unsafe|@unchecked'` finds nothing outside `Sources/PactFFI`.
- The 27.1 runtime now logs "Malformed bundle does not contain an identifier" from `simctl` after the 27.2 install. That's harmless here; the 27.2 runs don't use it.
