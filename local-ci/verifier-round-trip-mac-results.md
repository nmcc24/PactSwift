# PR A Mac verification: `claude/project-thread-82maq1`

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2.1, iOS 27.2 simulator (24B114, iPhone 18 Pro), core 0.5.13. I used a fresh clone in a folder named `PactSwift`.

- **First head:** `bc56053`, the 4 commits on `origin/main` `bcc9d3c`.
- **Rerun head:** `2de8265`, which adds the cloud fixups `aa07b82`, `1dd0172` and `2de8265`. Every step below was rerun there.
- **My two fixups:** on `local-ci/verifier-round-trip-fixups`, fast-forward from `2de8265`. The final tree is `b40507e`.

Mutation logs, the mutation runner and the step scripts are in `local-ci/verifier-round-trip-mac/`, with local paths scrubbed.

## Fixups

| SHA | Fixup of | Why |
|---|---|---|
| (mine: `c656e0e`, identical to the cloud's `aa07b82`) | `7acae3d` | Compile error at `bc56053`: `RoundTripTests.swift:23`, `#expect(report.interactions.allSatisfy(\.passed))`. In the macro expansion: "call can throw, but it is not marked with 'try' and the error is not handled" ("call is to 'rethrows' function, but argument function can throw"). The fix is `allSatisfy { $0.passed }`. The tree diff between `c656e0e` and `aa07b82` is empty. That was the only compile error in the 4 commits. |
| **`4e4b654`** | `7acae3d` (commit 3) | **A mutation gap: MR17 stayed green.** The harness's `two users exist` state seeded `["Mary", "Ann"]`, so Mary got id 42 there as well. `log.seeded.contains { $0.id == 42 && $0.name == "Mary" }` then held even when `a user exists` ignored its `name` parameter. The fix seeds `["Ann", "Joe"]` for two users, with a comment. MR17 is now red at `RoundTripTests.swift:35`, and nothing else changed (the all-users interaction uses type matchers). |
| **`b40507e`** | `2c0610f` (commit 1; the helper came with `1dd0172`) | **A flaky test: `malformedRequestLineIs400` and `headOverOneMebibyteIs413` failed with `POSIXErrorCode(rawValue: 50): Network is down`.** This happened 1 time in 30 runs while the main package's verifier tests ran alongside, and once during the mutation runs. See "The raw-connection flake" below. The fix: `exchange` no longer finishes the stream from `stateUpdateHandler` on `.failed`. Under load it fails 0 of 40 runs (it was 1 in about 15), and 0 of 20 quietly. |

### The raw-connection flake

- **Symptom:** under load, roughly 1 in 15 runs of the raw-connection tests failed with "Network is down".
- **What the instrumented copy showed:** I instrumented `exchange` in a throwaway copy, never pushed. **Every** raw connection ends in `.failed(POSIXErrorCode(rawValue: 50): Network is down)` once both sides have closed, passing runs included: 2 per run, in 80 of 80 connections.
- **Why the test sometimes failed:** the helper finished the stream with that error. When the `.failed` state came before the receive callback delivered the reply, the test threw. Our own `defer connection.cancel()` then cancelled the pending receive (`Operation canceled`, error 89).
- **With the fix, the reply always arrives:** I removed the state handler and let the receive callback decide. All 80 connections still ended in `.failed(50)`, but none failed in 40 runs under load, and the receive callback never reported an error.
- **Ruled out:** the server isn't resetting the connection. I tried making the server half-close (send the reply with `.finalMessage`, then read until the client's FIN). That made it fail 40 of 40, because the client's `.failed` always won the race. I kept the server unchanged.

## Step 1: the head

All of these ran at `2de8265` plus `4e4b654` and `b40507e`. At `bc56053` plus the compile fix, every result was the same.

| Check | Result |
|---|---|
| `Scripts/check-upcoming-features`, `Scripts/check-unsafe` (and the word search outside PactFFI: 0) | pass |
| `Scripts/check-compile-failures` | pass, 27 s |
| `swift build --build-tests` (main package) | pass, 0 warnings |
| Client `swift test -c debug` and `-c release`, with `--disable-testable-imports -Xswiftc -warnings-as-errors` | pass, 0 warnings. RoundTripTests, BreakingChangeTests, UsersServiceTests and UsersAPITests passed in both configurations. Run lines: "5 tests in 2 suites" (round trip), "13 tests in 1 suite" (UsersServiceTests), "2 tests in 1 suite". |
| "📲 Build the client package for an iOS device", run as `build.yml` writes it (fresh `-derivedDataPath`, Release, `CODE_SIGNING_ALLOWED=NO`) | pass: `UserClientTests.xctest`, `UsersProviderTests.xctest` and `UsersRoundTripTests.xctest` built; no IOKit. |
| "🧪 Test the client package on the iOS simulator", run as `build.yml` writes it (`-scheme UserClient`, then `Scripts/simulator-test-report` from the root with the three `--expect-target`s) | pass: 20 passed, 0 failed. UserClientTests 2, UsersProviderTests 13, UsersRoundTripTests 5. All ran, 0 relaunches. 20 s for build and test. |
| The main package's simulator steps (`PactSwift-Package`, 3 `--expect-target`s) | pass: 546 passed. PactFFITests 57, PactSwiftTests 397 (4 known issues), PactSwiftVerifierTests 87. Unchanged. |
| `Scripts/check-action-pins` | pass, 18 actions |

I didn't run `actionlint` or `shellcheck`: they aren't installed on this Mac.

**Timing note:** the first release run of the round-trip suites took 9 to 11.7 s per test. Every later run took 0.3 to 1.4 s (debug and release).

## Step 2: each commit on its own

- **How:** a local autosquash (`GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/main`), then `git rebase --exec commit-check.sh origin/main`. The autosquashed tree is identical to the head's. Nothing was pushed.
- **What `commit-check.sh` runs on each commit:**
  - the four scripts;
  - `swift build --build-tests` with no `warning:`;
  - the client tests in debug and release, which must have a passing run and none failed;
  - this commit's own `build.yml` client device and simulator steps, extracted and run as written.
- **Result:** I ran it three times (on `bc56053` plus the compile fix, on `2de8265`, and on `b40507e`), and every run passed.

The final run, on `b40507e`:

| Commit (squashed) | macOS client suites | Device step | Simulator step |
|---|---|---|---|
| 1 `e00304b` Add a users provider | UsersServiceTests, UsersAPITests | UserClientTests, UsersProviderTests | (no step yet) |
| 2 `2225291` Run the client package's tests on the simulator | the same | the same | 15 passed; UserClientTests and UsersProviderTests ran |
| 3 `6f7852e` Verify the users client's pact | + RoundTripTests | + UsersRoundTripTests | 18 passed; all three ran |
| 4 `eca1eee` Check that a breaking provider change fails | + BreakingChangeTests | the same | 20 passed; all three ran |

## Step 3: flakiness

| Run | Result |
|---|---|
| 20 macOS runs, `--filter 'RoundTripTests\|BreakingChangeTests'` (at `aa07b82`) | 20 of 20 passed. The slowest test took 0.301 s (`renamedFieldFailsWithAUsefulMessage`). |
| 20 macOS runs, `--filter 'RoundTripTests\|BreakingChangeTests\|UsersServiceTests'` (at `4e4b654`) | 20 of 20 passed. Slowest: round-trip run 0.377 s, UsersServiceTests run 0.042 s. |
| 5 simulator runs, `-only-testing:UsersRoundTripTests` (at `aa07b82`) | 5 of 5 passed; the slowest run took 0.342 s. |
| 5 simulator runs, `-only-testing:UsersRoundTripTests -only-testing:UsersProviderTests` (at `4e4b654`) | 5 of 5 passed; the slowest run took 0.401 s. |
| 5 runs of the CI simulator step (at `b40507e`) | 5 of 5 passed. |
| Under load: the client suites while `swift test --filter PactSwiftVerifierTests` loops alongside | At `4e4b654`: **1 of 30 failed** (the raw-connection flake). At `b40507e`: 0 of 40. Quiet, at `b40507e`: 0 of 20. |

**Order of the "all users" mismatches:** I added a throwaway local commit that prints the order. **It varied:**
- on macOS, `$[0]` came first in 15 of 20 runs and `$[1]` in 5;
- on the simulator, `$[0]` came first in 2 of 5 runs and `$[1]` in 3.

The tests compare these as a set, so they passed either way.

## Step 4: mutations

**How they ran:** each mutation was applied to the working tree, run with `swift test --package-path Tests/ClientPackage --disable-testable-imports` (macOS, debug, every client suite), then reverted with `git checkout -- .`. That stands in for a throwaway local commit; nothing was committed or pushed. The simulator and device mutations ran the CI steps instead. All results are from `4e4b654`, except where it says otherwise.

In the "Actual" column:
- **"Collateral"** means other tests turned red because they share the mutated harness or service, which is expected.
- **"UsersServiceTests red"** means the provider's own app tests caught the change.

| # | Mutation | Expected | Actual | Verdict |
|---|---|---|---|---|
| MR1 | `.v1` encodes `fullName` | round trip red; `renamedFieldFailsWithAUsefulMessage` green | `consumerPactVerifiesAgainstTheService` red, "3 of 4 interactions failed" with the `name` lines. `renamedFieldFailsWithAUsefulMessage` **green**. Collateral: `wrongStatusFailsWithTheStatus` red; UsersServiceTests red (`fetchesAUser`, `listsUsersSortedById`, `createsAUserWithALocation`). | ✓ |
| MR2 | `writePact` returns without `run` | round trip red with the zero-interaction line; `pactFileComesFromTheConsumer` red | both red. The round trip gives "provider verification failed: the Pact core verified no interaction". Collateral: both BreakingChangeTests (0 interactions). | ✓ |
| MR3 | verify before `writePact` | red, zero-interaction line | `consumerPactVerifiesAgainstTheService` red: "the Pact core verified no interaction". Nothing else. | ✓ |
| MR4 | `{}` for `a user exists` (the user is still added) | red: `GET /users/1`, `$ -> Actual map is missing the following keys: id, name`, `expected 200 but was 404` | red: "1 of 4 interactions failed", "- user-client: a request for a user (given a user exists): $ -> Actual map is missing the following keys: id, name; expected 200 but was 404". Collateral: `renamedFieldFailsWithAUsefulMessage` (same harness). The test never reaches `GET /users/1` in the log, because it throws at `verify`. Spike S3 recorded that request for this exact case. | ✓ |
| MR5 | default `seedUser: false` | round trip red naming `a request for a user` and `expected 200 but was 404`; `wrongStatusFailsWithTheStatus` green | the same text as MR4. `wrongStatusFailsWithTheStatus` **green**. Collateral: `renamedFieldFailsWithAUsefulMessage`. | ✓ |
| MR6 | `"id": .equalTo(1)` | round trip red | red: "- user-client: a request for a user (given a user exists): $.id -> Expected 42 (Integer) to be equal to 1 (Integer)". Also red: `pactFileComesFromTheConsumer` (`$.id` is `["equality"]`) and `renamedFieldFailsWithAUsefulMessage`. | ✓ |
| MR7 | BreakingChangeTests uses `.v1` | `renamedFieldFailsWithAUsefulMessage` red | only that test is red. | ✓ |
| MR8 | provider name `"user"` | red, zero-interaction line | round trip red: "the Pact core verified no interaction". Collateral: both BreakingChangeTests (0 interactions). | ✓ |
| MR9 | drop `email` | (corrected) UsersRoundTripTests green; UsersServiceTests red | RoundTripTests and BreakingChangeTests **green**. UsersServiceTests red: `fetchesAUser`, `listsUsersSortedById`, `createsAUserWithALocation`, `secondReleaseRenamesNameToFullName`. | ✓ |
| MR10 | simulator step with `-skip-testing:UsersRoundTripTests` | report fails naming UsersRoundTripTests | step exit 1: "error: the test output holds no Swift Testing run line for test target UsersRoundTripTests (was it left out of the scheme?)". The other two targets passed (15 tests). | ✓ |
| MR11 | add a `UsersProvider` library product, no scheme change | the device check fails naming a missing bundle, and the simulator step fails | **both fail.** The device step stops at the first missing bundle: "error: the client package's device build made no UserClientTests bundle". The simulator step: `xcodebuild: error: Scheme UserClient is not currently configured for the test-without-building action.` (exit 66), and the report names all three targets as missing ("no Swift Testing run line for test target …") and says "the bundle counts no passed test". | ✓ |
| MR12 | `Location: /people/<id>` | red on `a request to create a user` | red: "- user-client: a request to create a user (given no users exist): Mismatch with header 'Location': Expected '/people/42' to match '^/users/[0-9]+$'". Collateral: both BreakingChangeTests; UsersServiceTests `createsAUserWithALocation`. | ✓ |
| MR13 | `POST /users` answers 200 | red, `expected 201 but was 200` | red: "- user-client: a request to create a user (given no users exist): expected 201 but was 200". Collateral: both BreakingChangeTests; UsersServiceTests `createsAUserWithALocation` and `secondReleaseRenamesNameToFullName`. | ✓ |
| MR14 | `two users exist` seeds nobody | red on `a request for all users` | red: "- user-client: a request for all users (given two users exist): $ -> Expected [] (size 0) to have minimum size of 1". Collateral: both BreakingChangeTests. | ✓ |
| MR15 | options without `stateChangeURL` | red; record which interactions fail | red: "2 of 4 interactions failed". `a request for a user` fails with "$ -> Actual map is missing the following keys: id, name; expected 200 but was 404" (no state: `/users/1` and an empty store), and `a request for all users` with "$ -> Expected [] (size 0) to have minimum size of 1". The missing-user and create interactions pass. Collateral: both BreakingChangeTests. This run also had the raw-test flake (`malformedRequestLineIs400`, "Network is down"), which is unrelated and fixed by `b40507e`. | ✓ |
| MR16 | interaction 1 `"name": "Mary"` (no matcher) | `pactFileComesFromTheConsumer` red; round trip green | only `pactFileComesFromTheConsumer` red (`RoundTripTests.swift:54`, `$.name` rules → nil). | ✓ |
| MR17 | `a user exists` seeds `"X"` | only `consumerPactVerifiesAgainstTheService` red, via the Mary check | **at `2de8265`: everything green (a gap).** At `4e4b654`: only `consumerPactVerifiesAgainstTheService` red, at `RoundTripTests.swift:35`: `await log.seeded.contains { $0.id == 42 && $0.name == "Mary" }`. | ✓ after `4e4b654` |
| MR18 | a deliberately failing `#expect` in RoundTripTests, simulator step | the report fails naming it | step exit 65: "Failed: RoundTripTests.pactFileComesFromTheConsumer() (seen in result bundle, xcodebuild's Failing tests list, Swift Testing output)", with `::error file=Tests/ClientPackage/Tests/UsersRoundTripTests/RoundTripTests.swift,line=44,…`. | ✓ |

## Core texts compared with the brief and spike S2

- **No core text differed** from spike S2, or from the strings the tests pin.
- **New texts seen in the mutations** (core 0.5.13):
  - `$.id -> Expected 42 (Integer) to be equal to 1 (Integer)` (MR6);
  - `Mismatch with header 'Location': Expected '/people/42' to match '^/users/[0-9]+$'` (MR12);
  - `expected 201 but was 200` (MR13);
  - `$ -> Expected [] (size 0) to have minimum size of 1` (MR14 and MR15).
