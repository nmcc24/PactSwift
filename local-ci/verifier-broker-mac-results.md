# Verifier broker (PR B): Mac results

These are local-CI results, not for merge. They were run on `local-ci/verifier-broker-wip` at 7d56479, plus fixup 44b7662.

**Machine:** macOS 27.2.1, Xcode 27.2 (27B52), Swift 6.4.2, iPhone 18 Pro simulator on iOS 27.2. Logs are in
`local-ci/verifier-broker-mac/`, with paths scrubbed to `$CHECKOUT`, `$TMP`, `$HOME` and `$USER`. The step
scripts are the `run` blocks extracted from `.github/workflows/build.yml` by `run-step.py`.

## Step 1: build and test as CI does

| Step | Result |
| --- | --- |
| Check action pins, py_compile, test-pact-diff, test-simulator-test-report, test-release, test-vm-runner-job-guard, test-check-time-limits, test-unfinished-tests, check-unsafe, check-large-files, check-upcoming-features | all exit 0 |
| `check-time-limits` | 576 tests in 78 files, each with a time limit |
| shellcheck, actionlint | not run (not installed; nothing was installed) |
| `swift build --build-tests` | exit 0, 0 warnings (`build.log`) |
| `swift test` (script, `NO_COLOR`, golden output) | exit 0. Swift Testing runs: 90, 402 (4 known issues) and 59 tests, all passed (`swift-test.log`) |
| `check-compile-failures` | exit 0 (`cf.log`) |
| Client package, debug and release | exit 0; 2 + 13 + 5 tests passed in each (`client.log`) |
| `check-parallel-processes swift` | exit 0 (`par.log`) |
| iOS simulator: build-for-testing, wait, test, report (`m1`–`m4`) | all exit 0. Bundle: 555 passed, 0 failed. PactFFITests 57, PactSwiftTests 402, PactSwiftVerifierTests 91, all ran. 0 relaunches; every test that started also finished |
| iOS device build-for-testing, IOKit check (`m5`) | exit 0 |
| Release build for the iOS simulator (`m6`) | exit 0 |
| Client package, iOS device, `UserClient-Package` | exit 0. All three test bundles built; no IOKit (`device.log`) |
| Client package, iOS simulator, `UserClient-Package` | exit 0. 20 passed, 0 failed. UserClientTests 2, UsersProviderTests 13, UsersRoundTripTests 5; all three ran, 0 relaunches (`clientsim.log`) |
| Golden comparison (macOS and iOS) | exit 0. 131 files, 179 differences, all explained, 0 problems (`golden.log`) |
| `check-api-breaks` | exit 0. No v2.* tag in the history yet |

The publish tests passed on the first run, with no stub corrections needed:
- `publishesTheVerificationResult`;
- `publishesAFailedVerification`;
- `publishesNothingWithoutPublishResults`.

PR B's client simulator step is still the pre-b9e3ff9 version (`-quiet`, no `unfinished-tests`). Rebasing PR B onto
PR #49 brings in b9e3ff9's version, with the `UserClient-Package` scheme change applied to it.

### What the core sends when it publishes

These were recorded with a throwaway test against the stub broker (`publish-requests-record.log`). Every request
carries the auth header.

- **Without tags or a branch:** one `POST …/pact-version/stub/verification-results`:
  `{"providerApplicationVersion":"1.2.3","success":true,"testResults":[],"verifiedBy":{…"implementation":"Pact-Rust","version":"1.6.0"}}`.
  `testResults` is empty even though one interaction was verified. `buildUrl` is added when a build URL is set.
- **With a branch:** `GET` the pact's `pb:provider` link, then `PUT /pacticipants/<provider>/branches/main/versions/1.2.3`
  with body `{}` (its `pb:branch-version` link), then the result's `POST`. Neither the branch nor the tags appear in
  the result's body.
- **With tags:** `GET` the pact's `pb:provider` link, then one
  `PUT /pacticipants/<provider>/versions/1.2.3/tags/<tag>` with `{}` per tag, in the order given (`pb:version-tag`),
  then the `POST`.
- **With both:** the branch PUT first, a second `GET` of the provider, then the tag PUTs, then the `POST`.
- The `for-verification` POST carries `providerVersionBranch` and `providerVersionTags` either way.

**The core never reports a publishing failure to the caller.** Before the fixup, the stub's pact had no
`pb:provider` link. With a branch or tags set, the core then logged
`Publishing of verification results failed with an error: Error with a HAL link - Link 'pb:provider' was not found`,
published nothing at all, and `verify` still returned a passing report. A `404` on the results POST is also only
logged (`mutA.log`). Nothing in `PactSwiftVerifier`'s API can observe a failed publish.

### Fixup 44b7662 (fixup of 261744d)

- `Pacts.publishingBroker` now has the `pb:provider` link in the pact's `_links`, a provider resource with
  `pb:branch-version` and `pb:version-tag`, and `200 {}` for PUTs under `/pacticipants/<provider>/`.
- New test `publishesTheProviderBranchAndTags` checks:
  - the PUTs are exactly the branch version, then tags `prod` and `ios`, each with the bearer token;
  - the last request is the result's POST;
  - the result names version 1.2.3 and has no branch or tag keys.
  It passed 5 of 5 runs.
- `publishesNothingWithoutPublishResults` now also requires that no PUT was sent.
- Mutations of `Options+Plan.swift`: passing `providerBranch: nil` to `setPublishOptions` turns the new test red, and
  so does passing `providerTags: []` (`mutation-tags-dropped.log` holds the last one).

## Step 2: real broker

Run with the owner's OK, on `local-ci/verifier-broker-v2` at 805b62e, plus fixup d176641. Docker Desktop 4.100.0
(engine 29.9.3, arm64), image `pactfoundation/pact-broker:2.143.0-pactbroker2.121.0` pinned by digest. Logs are in
`local-ci/verifier-broker-mac/real-broker/`.

- **First attempt at 805b62e:** exit 64, before Docker was used.
  - The script ran `swift build --build-tests … --disable-testable-imports`, and `swift build` has no such option
    (only `swift test` does).
  - Nothing in Tests/BrokerCheck uses `@testable`, so **fixup d176641** (fixup of 7c63200) drops the flag from the
    build and from the `swift test --skip-build` run, which then use the same flags.
- **`Scripts/broker-check` on macOS:** exit 0, "Broker check passed against 2.143.0-pactbroker2.121.0"
  (`broker-check-macos.log`). `brokerVerifiesAndPublishes` passed in 3.7 s:
  - the pact was written and published, and the consumer version tagged;
  - release v1 verified both interactions from the broker, with the result published (branch `main`, build URL),
    and the matrix row for pv-1 has `success == true`;
  - release v2 (the breaking `.v2` expectation) failed both interactions with "Actual map is missing the following
    keys: name", as `verificationFailed`, and the matrix row for pv-2 has `success == false`.
- **`Scripts/broker-check --simulator <iOS 27.2 sim>`:** exit 0. The xcodebuild test passed, the result bundle has
  1 passed and 0 failed, and the test took 1.9 s (`broker-check-simulator.log`).
- **Docker not running** (checked before this step, at dc3eadd):
  - the script says "error: Docker is not running; start Docker Desktop first, wait until its engine runs, and run
    this again" and exits 1, with or without `--simulator`;
  - a bad argument prints the usage line and exits 2.
- **Cleanup:** every run removed its container (`docker ps -a` was empty after each one, the failing mutation run
  included).
  - Docker Desktop was then quit. Quitting it by AppleScript stopped the VM, but the app reported "the Docker
    Desktop VM stopped unexpectedly", opened its error dialog (Quit / Reset to factory defaults) and stayed open.
    `docker desktop stop` hung too.
  - The app's processes were ended with SIGTERM (Reset was not touched), and so was the `docker-agent` the start
    had left behind. No Docker process is left.
  - The pulled image (946 MB) stays in Docker's storage.

## Step 3: mutations

- **(a) The stub's results route answers `404`:** the mutation survives. All 5 BrokerRequest tests pass (`mutA.log`).
  The POST is still logged by the stub, and the core swallows the 404, so the test can't tell. Making it red would
  need the verifier to surface publish failures, which the core does not report through the FFI. The real check
  (BrokerCheck reading the broker's matrix) is the only test that would catch a result the broker refused.
- **(b) `publishResults` off in the real check** (throwaway, `publishResults: nil`): caught. broker-check exits 1,
  and both matrix assertions fail (`verificationResult?.success → nil` for pv-1 and pv-2). The matrix still has
  one row each, without a verification result (`mutation-b-publish-results-off.log`).
- **(c) Back to scheme `UserClient` in the client steps:** caught by both.
  - Device step: exit 1, "the client package's device build made no UserClientTests bundle" (`mutC-device.log`).
  - Simulator step: exit 66. The report fails on all three expected targets and on "the bundle counts no passed
    test" (`mutC-sim.log`).
