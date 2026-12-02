# PR 9 spike results (S9-0 to S9-L)

Run on 2026-12-02 on the owner's Mac against `local-ci/pr9-brief.md` (revision 1) section 4, from branch `local-ci/pr9-spike` (`88e94bc`).

- Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2 arm64. `xcode-select` already pointed at Xcode 27.2, so the `sudo xcode-select` step was skipped.
- `PactFFI.xcframework.zip` from `pact-ffi-0.5.13-1`, SHA-256 `d479390521950e2637c68d4843737dfae528883ab738ac04fd5f81792b7c4527` (matches).
- The scratch package is committed as `local-ci/pr9-spike-package/` (without the xcframework). Raw logs are in `local-ci/pr9-spike-package/logs/`; every `SPIKE` line from both platforms is in `macos.log` and `ios.log`. Local paths are replaced with `$SPIKE_DIR`.
- That folder holds Swift files with pointer types (spike code, as the brief says). `Scripts/check-unsafe` would flag them, so this branch is not for merging.

## Summary

| Spike | Brief's expectation | Result (macOS and iOS simulator agree) | Matches |
|---|---|---|---|
| S9-0 | The stub compiles under Swift 6 with no `@unchecked` | Compiles with no warnings via `swift build`, the simulator build and the device build. The actor variant wasn't needed | yes |
| S9-A | `code=0` | `code=0` on both | yes |
| S9-B | `code=1`, the JSON shape from the header | `code=1` for both. The shape matches 11.2, with typed `actual`/`expected` (see below) | yes, with a detail |
| S9-C | POST JSON first, no teardown, passes without a URL | Exactly as expected | yes |
| S9-D | Named: only `user.json`. Unnamed: fails "no pacts". File with a NULL name: verified | Named: only `user.json`, passes. **Unnamed: `code=0`, `result:true`, zero interactions.** File with a NULL name: verified | **no** (unnamed) |
| S9-E | Non-zero, "no pacts" | **`code=0`, `result:true`, empty output, zero interactions** | **no** |
| S9-E2 (extra) | Row 27 assumes the core treats no pacts as an error by default | **`set_no_pacts_is_error(1)` returns 0 but changes nothing: an empty directory and an unnamed directory still give `code=0`** | **no** |
| S9-F | Regex with partial match: counts 1 / 2 / 2 / 2 | 1 / 2 / 2 / 2 | yes |
| S9-F2 | URL verifies; the consumer filter selects ConsumerA only | As expected | yes |
| S9-G | Round trip under 1 s | 0.0009 s (macOS), 0.0013 s (iOS) | yes |
| S9-H | All `0` | `[0, 0, 0, 0]` on both | yes |
| S9-I | Selectors, tags, branch, pending and WIP in the body; returns 0; NULL arrays accepted; non-zero exit | All as expected, **after a change to the stub broker**: the core GETs the for-verification link before it POSTs | yes (stub changed) |
| S9-J | Fails at about 1 s | Fails at 1.004 s (`code=1`) | yes |
| S9-K | `BUILD SUCCEEDED` | `BUILD SUCCEEDED`. Extra check: `build-for-testing` for the device links the test bundle without IOKit | yes |
| S9-L | `-Package` scheme runs the tests; the product scheme has no test action | `Extra`, `Spike`, `VerifierSpike-Package`. The `-Package` scheme ran 11 of 11; `Spike` is "not currently configured for the test action" | yes |

**Deviation in the environment:** the Mac has no iOS 27.2 simulator runtime. The only runtime installed is iOS 27.1, and its only device type is "iPhone Duo". Installing 27.2 needs a large download, which I didn't start without the owner's go-ahead. I created a dedicated `PR9 Spike iPhone Duo` (iOS 27.1) and ran the iOS steps on it, built with the iOS 27.2 simulator SDK. `Scripts/ci-simulator 'iOS 27.2'` therefore fails on this Mac after 18 attempts. Section 18 will hit the same wall until the 27.2 runtime is installed (`xcodebuild -downloadPlatform iOS`).

## S9-0: compile

Command: `swift build --build-tests` (clean), then the two `xcodebuild` runs below.

Output: `Build complete!`, with no `warning:` or `error:` lines in our targets. (Xcode prints one tool notice, `appintentsmetadataprocessor ... Metadata extraction skipped`, which isn't ours.)

Answer: `StubServer.swift` (13.1), `Pacts.swift` (13.2), `Gate.swift` (13.4) and `withTemporaryDirectory` (13.3) compile as given under Swift 6 / tools 6.4, with no `@unchecked`. `NWListener`, `NWConnection` and `NWListener.State` cross isolation as the brief assumed.

## S9-A: file source

Command: `PACT_LOG_LEVEL=info swift test`, and `xcodebuild test -scheme VerifierSpike-Package -destination id=<iOS 27.1 iPhone Duo>`.

Raw lines:
```
SPIKE a_fileSource: code=0 seconds=0.14          (iOS: code=0 seconds=0.24)
SPIKE a_fileSource request: GET /users/1 headers=[accept: */*, accept-encoding: gzip,deflate, host: 127.0.0.1:<port>, user-agent: pact_verifier/1.6.0] body=
```
JSON (macOS, verbatim):
```json
{"errors":[],"interactionResults":[{"consumer":"VerifierTestConsumer","description":"a request for user 1","duration":"6ms","pending":false,"provider":"VerifierTestProvider","providerStates":[],"result":"OK"}],"notices":[],"output":["\nVerifying a pact between VerifierTestConsumer and VerifierTestProvider","","  a request for user 1 (0s loading, 6ms verification)","    returns a response which","      has status code 200 (OK)","      includes headers","        \"Content-Type\" with value \"application/json\" (OK)","      has a matching body (OK)","",""],"pendingErrors":[],"result":true}
```
Answer: `code=0` on both platforms.

Observation, not in the brief: `pactffi_verifier_execute` **also prints the verifier text to the process's stdout**. In every log the text appears once from the core, then again from our `dump`. Captured `output` doesn't suppress it. With `set_coloured_output(0)` it has no ANSI codes. A test run in PR 9 will show this text in the test log. That may be fine, but the DocC should say so.

`PACT_LOG_LEVEL=info` produced no core log lines in either run.

## S9-B: mismatches

Raw lines: `SPIKE b_status: code=1`, `SPIKE b_body: code=1` (both platforms).

`b_status` JSON (macOS, verbatim):
```json
{"errors":[{"interaction":"Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","mismatch":{"interactionId":"","mismatches":[{"actual":500,"expected":200,"mismatch":"expected 200 but was 500","type":"StatusMismatch"}],"type":"mismatches"}}],"interactionResults":[{"consumer":"VerifierTestConsumer","description":"a request for user 1","duration":"1ms","mismatch":{"interactionId":"","mismatches":[{"actual":500,"expected":200,"mismatch":"expected 200 but was 500","type":"StatusMismatch"}],"type":"mismatches"},"pending":false,"provider":"VerifierTestProvider","providerStates":[],"result":"Error"}],"notices":[],"output":["\nVerifying a pact between VerifierTestConsumer and VerifierTestProvider","","  a request for user 1 (0s loading, 1ms verification)","    returns a response which","      has status code 200 (FAILED)","      includes headers","        \"Content-Type\" with value \"application/json\" (OK)","      has a matching body (OK)","","\nFailures:\n","1) Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","    1.1) has status code 200","           expected 200 but was 500","\nThere were 1 pact failures\n"],"pendingErrors":[],"result":false}
```
`b_body` JSON (macOS, verbatim):
```json
{"errors":[{"interaction":"Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","mismatch":{"interactionId":"","mismatches":[{"actual":"\"one\"","expected":"1","mismatch":"Expected 'one' (String) to be an integer","path":"$.id","type":"BodyMismatch"}],"type":"mismatches"}}],"interactionResults":[{"consumer":"VerifierTestConsumer","description":"a request for user 1","duration":"2ms","mismatch":{"interactionId":"","mismatches":[{"actual":"\"one\"","expected":"1","mismatch":"Expected 'one' (String) to be an integer","path":"$.id","type":"BodyMismatch"}],"type":"mismatches"},"pending":false,"provider":"VerifierTestProvider","providerStates":[],"result":"Error"}],"notices":[],"output":["\nVerifying a pact between VerifierTestConsumer and VerifierTestProvider","","  a request for user 1 (0s loading, 2ms verification)","    returns a response which","      has status code 200 (OK)","      includes headers","        \"Content-Type\" with value \"application/json\" (OK)","      has a matching body (FAILED)","","\nFailures:\n","1) Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","    1.1) has a matching body","           $.id -> Expected 'one' (String) to be an integer","\nThere were 1 pact failures\n"],"pendingErrors":[],"result":false}
```
Shape, as recorded:
- Top level: `errors`, `interactionResults`, `notices`, `output` (an array of strings), `pendingErrors`, `result` (Bool).
- `interactionResults[]`: `consumer`, `provider`, `description`, `duration` (text such as `"6ms"` or `"1.004s"`), `pending`, `providerStates` (**plain strings** in this core), `result` (`"OK"` or `"Error"`), and `mismatch` only when `Error`.
- `mismatch`: `{"type":"mismatches","interactionId":"","mismatches":[{"type","mismatch","expected","actual","path"?}]}`, or `{"type":"error","interactionId":"","message":"..."}` (seen in S9-I and S9-J).
- `errors[]`: `{"interaction": "<pact> - <description>", "mismatch": <same object>}`.

Answer: matches 11.2, with one decoding detail. **`expected` and `actual` are JSON numbers in a `StatusMismatch` and strings in a `BodyMismatch`.** The private `Decodable` types must not declare them as `String`, or decoding the whole report fails. Simplest: don't decode `expected`/`actual` at all, since 11.1 only uses the `mismatch` text. Each mismatch has a readable `mismatch` text, and `path` is present for body mismatches. Decision table row "S9-B shape differs" applies only to that detail. The two documents above are the decoding fixtures.

## S9-C: provider state

Raw lines (macOS; iOS is identical apart from the port):
```
SPIKE c_withURL request: POST /provider-states headers=[accept: */*, accept-encoding: gzip,deflate, content-length: 60, content-type: application/json, host: 127.0.0.1:<port>, user-agent: pact_verifier/1.6.0] body={"action":"setup","params":{"id":1},"state":"user 1 exists"}
SPIKE c_withURL request: GET /users/1 ...
SPIKE c_withURL: code=0
SPIKE c_noURL: code=0
```
Answer: the state change is a POST to the given path with `Content-Type: application/json` and body `{"action":"setup","params":{"id":1},"state":"user 1 exists"}`. It is sent before the interaction, and there is no teardown request. Without a state URL, the run passes (the interaction's result still lists `providerStates: ["user 1 exists"]`). As expected.

## S9-D: directory and provider name

Raw lines: `d_named: code=0` (1 interaction, `user.json` only; `OtherProvider`'s pact isn't verified), `d_unnamed: code=0`, `d_fileUnnamed: code=0` (1 interaction). Same on iOS.

`d_unnamed` JSON: `{"errors":[],"interactionResults":[],"notices":[],"output":[""],"pendingErrors":[],"result":true}`

Answer: a directory source **is** filtered by provider name, so rule V5 stays. With a NULL name, no pact matches. **But the run passes (`code=0`, `result:true`, zero interactions) instead of failing with "no pacts".** A file source with a NULL name is verified. See S9-E for the consequence.

## S9-E: empty directory

Raw line: `SPIKE e_empty: code=0 seconds=0.09`. Output text is empty (`""`), JSON `{"errors":[],"interactionResults":[],"notices":[],"output":[""],"pendingErrors":[],"result":true}`. Same on iOS.

Answer: **disagrees with the brief.** An empty directory verifies "successfully", with zero interactions and no text.

### S9-E2 (extra spike, added to check row 27)

Section 9 row 27 says "`set_no_pacts_is_error` not called: the core's default (no pacts is an error)", and test `emptyDirectoryFails` relies on it. I added an optional `noPactsIsError` to `SpikeConfig` (it calls `pactffi_verifier_set_no_pacts_is_error` after `set_coloured_output`) and the test `e2_noPactsIsError`.

```
SPIKE e2_emptyDefault: code=0
SPIKE set_no_pacts_is_error(true) returned 0
SPIKE e2_emptyIsError: code=0
SPIKE set_no_pacts_is_error(false) returned 0
SPIKE e2_emptyNotError: code=0
SPIKE set_no_pacts_is_error(true) returned 0
SPIKE e2_unnamedDirIsError: code=0
SPIKE set_no_pacts_is_error(true) returned 0
SPIKE e2_fileIsError: code=0      (1 interaction, unaffected)
```
Same on iOS (`logs/ios-e2.log`). Every empty run's JSON is `{"errors":[],"interactionResults":[],...,"result":true}`.

Answer: in core 0.5.13, **`set_no_pacts_is_error(1)` doesn't make a directory with no matching pacts fail.** The flag apparently only affects the broker path, where S9-I does report "No pacts found" as an error. The 4.4 table has no row for this. Per section 2 ("a test fails in a way this brief does not predict: stop and report"), this needs a decision before commit 4. Options:
1. The library treats a successful run with zero `interactionResults` as a failure: `verificationFailed` with the 11.3 line "the Pact core verified no interaction". This keeps `emptyDirectoryFails` and the 1.x meaning, and covers an unnamed or misnamed provider too. Row 27 becomes "not called; the library fails a run that verified nothing".
2. Accept the core's behaviour: an empty directory passes. `emptyDirectoryFails` becomes `emptyDirectoryVerifiesNothing`, and DocC says so.

I recommend option 1: a provider test that silently verifies nothing is the failure mode the 1.x tests guarded against.

## S9-F: filters

Raw lines and interaction counts (both platforms): `f_stateA` 1 (user 1), `f_stateAlternation` 2 (users 1 and 2), `f_stateSubstring` 2 (users 1 and 2), `f_descriptionAlternation` 2 (users 1 and 3). All `code=0`.

Answer: `filter_state` and `filter_description` are regular expressions with partial (search) matching, and `(?:a)|(?:b)` selects both. As expected: V8b is not needed, and the join in 9.1 stands. One consequence of partial matching: a single 1.x value such as "state" also selects "state A" and "state B". That's 1.x's command-line meaning too, so nothing changes.

## S9-F2: URL source and consumer filter

Raw lines: `f2_url: code=0` (1 interaction), `f2_consumers: code=0` with one interaction, consumer `ConsumerA` (ConsumerB's `b only` isn't verified). Same on iOS.

Answer: as expected.

## S9-G: does a mock server wait for a verification?

Raw lines: `SPIKE g_lock: a mock server round trip took 0.0008870363235473633 s while a verification waited` (iOS: 0.0013179779052734375 s), then `g_lock: code=0`.

Answer: no. A mock server is created and freed while a verification is held inside a provider request. As expected.

## S9-H: parallel verifications

Raw line: `SPIKE h_parallel codes=[0, 0, 0, 0]` on both platforms.

Answer: four verifications on four queues all pass. A queue per verification (decision 4) stands. Their stdout texts interleave in the process log (see S9-A).

## S9-I: broker request

**Change to the scratch package:** with 13.2's `Pacts.broker()` as written, the run never reached the POST. pact_verifier 1.6.0 navigates the HAL link with a **GET** of `/pacts/provider/VerifierTestProvider/for-verification`, then POSTs to that resource's `self` link. The stub answered the GET with 404, and the core reported "No pacts found" without a POST (raw: first run in `logs/macos.log`). I added this route to `Pacts.broker()`, before the POST case:
```swift
case "GET" where request.path.hasSuffix("/for-verification"):
  return .json(200, #"""
    {"_links": {"self": {"href": "http://\#(host)\#(request.path)"}}}
    """#, contentType: "application/hal+json")
```
PR 9's `Support/Pacts.swift` needs the same route, and `BrokerRequestTests` should expect three requests per run (GET `/`, GET for-verification, POST for-verification).

Raw lines after the change (`logs/macos-broker.log`; iOS identical):
```
SPIKE broker_source_with_selectors returned 0      (all three runs)
SPIKE i_full: code=1 / i_basicNilArrays: code=1 / i_basicEmptyArrays: code=1
GET / ... authorization: Bearer test-token, accept: application/hal+json, application/json
GET /pacts/provider/VerifierTestProvider/for-verification ... authorization: Bearer test-token
POST /pacts/provider/VerifierTestProvider/for-verification headers=[accept: application/json, accept-charset: utf-8, content-type: application/json, authorization: Bearer test-token, ...] body={"providerVersionTags":["test","unit"],"includePendingStatus":true,"includeWipPactsSince":"2024-12-30","consumerVersionSelectors":[{"consumer":"Test-app","tag":"prod","fallbackTag":"main","latest":true}],"providerVersionBranch":"main"}
GET / ... authorization: Basic dGVzdC11c2VyOnRlc3QtcGFzcw==
POST ... body={"includePendingStatus":false,"consumerVersionSelectors":[]}      (NULL arrays)
POST ... body={"includePendingStatus":false,"consumerVersionSelectors":[]}      (empty arrays)
```
Error JSON: `{"errors":[{"interaction":"Failed to load pact","mismatch":{"interactionId":"","message":"No pacts found for provider 'VerifierTestProvider' matching the given consumer version selectors in pact broker 'http://127.0.0.1:<port>'","type":"error"}}],"interactionResults":[],...,"result":false}`

Answer: the field names are as expected (`consumerVersionSelectors`, `providerVersionTags`, `providerVersionBranch`, `includePendingStatus`, `includeWipPactsSince`). The core re-serialises each selector and drops nothing. `providerVersionTags`, `providerVersionBranch` and `includeWipPactsSince` are omitted when unset, not sent as empty or null. `broker_source_with_selectors` returns 0. NULL arrays and empty arrays are accepted and send the same body. Execute returns 1, because a broker with no pacts is an error, unlike S9-E. The provider name in the path comes from `set_provider_info`.

## S9-J: request timeout

Raw line: `SPIKE j_timeout: code=1 seconds=1.10` (iOS 1.29). The interaction fails after `"duration":"1.004s"` with `{"type":"error","message":"error sending request for url (http://127.0.0.1:<port>/users/1)"}`.

Answer: `request_timeout` is honoured. Note that the message doesn't say "timeout", so a test should assert the duration and failure, not the word.

## S9-K: generic iOS device build

Commands: `xcodebuild build -scheme VerifierSpike-Package -destination generic/platform=iOS` and, as an extra check, `xcodebuild build-for-testing` with the same scheme and destination.

Raw: `** BUILD SUCCEEDED **` (`logs/device.txt`) and `** TEST BUILD SUCCEEDED **` (`logs/device-build-for-testing.txt`).

Answer: yes. The plain `build` only compiles the static library targets and never links the core, so I also linked the test bundle for the device. Its `otool -L` lists SystemConfiguration, Security and UIKit and **no IOKit**. `nm` shows 24 `pactffi_verifier_*` symbols defined in it, and 0 undefined `IO…`/`kIO…` symbols. The macOS test bundle links IOKit, as expected. This confirms section 5's analysis: IOKit stays macOS-only. PR 9's section 18 device check should use `build-for-testing` (or build an app target) to prove linking.

## S9-L: schemes

`schemes.txt`:
```
Information about workspace "VerifierSpike":
    Schemes:
        Extra
        Spike
        VerifierSpike-Package
```
`product-scheme.txt`: `xcodebuild: error: Scheme Spike is not currently configured for the test action.` (exit 66)

The `VerifierSpike-Package` scheme ran all 11 `SpikeTests` on the simulator (`✔ Test run with 11 tests in 1 suite passed`, `** TEST SUCCEEDED **`).

Answer: as expected. With two products, Xcode generates `<Package>-Package`, which runs the test target, and the product scheme has no test action. CI should switch to `-scheme PactSwift-Package` (decision 9).

## What PR 9 must change in the brief, in short

1. **Needs a decision (S9-D/E/E2):** a directory with no matching pact passes with zero interactions, and `set_no_pacts_is_error(1)` doesn't change that. Row 27 and `emptyDirectoryFails` don't hold as written. Recommended: the library fails a run that verified no interaction (option 1 above).
2. `Support/Pacts.swift` `broker()` needs the GET for-verification route (S9-I). The broker tests see three requests per run.
3. The `VerificationReport` decoding must tolerate numeric and string `expected`/`actual` (S9-B), or not decode them.
4. The core also prints the verifier text to stdout (S9-A, S9-H); document it.
5. The section 18 device check should link (`build-for-testing`), not just `build` (S9-K).
6. The Mac has no iOS 27.2 simulator runtime; `Scripts/ci-simulator 'iOS 27.2'` fails locally until it's installed.
