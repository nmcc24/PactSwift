# Roadmap spikes (local run)

Machine: maintainer's Mac, macOS 27.2 (Darwin 27.2.0, arm64), Xcode 27.2 (27B52),
Apple Swift 6.4.2 (swiftlang-6.4.2.1.9). Base: `main` at `0b2a8b5`. Default SwiftPM build system on 6.4
is swiftbuild; `--build-system native` checked where noted.

## S3a: `@nonexhaustive public enum` (SE-0487) on Swift 6.4

**Answer: works with no flag.** It is not in `-print-supported-features` (neither upcoming nor
experimental: the only related entry is the upcoming `NonfrozenEnumExhaustivity`, enabled in 6), so
it is a plain language feature in 6.4.

Scratch packages: `s3a` (library `Lib` + executable `Client`, same package) with the real manifest's
settings (tools 6.4, `.v6`, `treatAllWarnings(as: .error)`, `strictMemorySafety()`, the six upcoming
features), and `s3a-client`, a separate package depending on `s3a` by path.

```swift
@nonexhaustive
public enum E: Error, Sendable {
  case invalidPact(reason: String)
  case verificationFailed(mismatches: [String])
}
```

1. **Library compiles**: `swift build` → `Build complete!`, no warning. Added to the real
   `PactError` locally (`@nonexhaustive` on `public enum PactError`): `swift build` and
   `swift build --build-tests` complete with no warning (the tests' exhaustive switches on
   `PactError` are in the same package, so unaffected). `Scripts/check-upcoming-features` passes
   (exit 0, "All of them are enabled in Package.swift, and every Swift target uses them.").
   Change reverted; it is not on this branch.
2. **Client in another package, exhaustive `switch` without `@unknown default`:**
   - Swift 6 mode (with or without warnings as errors, swiftbuild and native):
     **error** `switch covers known cases, but 'E' may have additional unknown values, possibly
     added in future versions` + note `handle unknown values using "@unknown default"`.
   - Swift 5 mode: **warning** `... possibly added in future versions; this is an error in the
     Swift 6 language mode` (so an error under warnings-as-errors).
   - Client in **the same package** (other module): no diagnostic at all, Swift 6 or 5 mode.
     SE-0487 treats the package as one domain.
3. **`catch let e as E` then `switch e` with `@unknown default`** in the other package compiles with
   warnings as errors and binds associated values: `case .verificationFailed(let m)` printed
   `bound ["m1"]`.
4. **Inside the defining module**: an exhaustive switch without `@unknown default` compiles with no
   diagnostic; one *with* `@unknown default` also compiles with no warning (no "default will never
   be executed"), under warnings as errors. Same for another module of the same package.
   So the attribute changes nothing for PactSwift's own code or its own test targets; only
   consumers in other packages must add `@unknown default` (an error for Swift 6 clients).

## S3: errors thrown by the body, and the `isolation:` parameter

Library change (local branch `spike/s3-run-shapes` off `0b2a8b5`, not pushed; the diff is
`spikes/s3/library-shapes.patch`): `run` becomes untyped `async throws -> R` (shape (a) can't be
`throws(PactError)`), and its body-error path reads `PACTSWIFT_SPIKE_SHAPE`:
- **a**: rethrow the body's error unchanged;
- **a2** (= a′): if the mock server had seen mismatches, throw a new
  `PactError.verificationFailedAfterBody(error, mismatches:)`, else rethrow unchanged;
- **b** (default): current `PactError.body(error, mismatches:)`.

Test package `spikes/s3` (depends on `../s3-lib` by path; Swift 6 mode, default settings): XCTest class
`S3XC` and Swift Testing suite `S3ST`, every body first making the expected request (`GET /ok` → 200)
and then throwing. "Mismatch" cases expect `GET /user` (200, `{"name":"x"}`) but request `GET /wrong`;
the mock server answers 500 (`{"error":"Unexpected-Request : …"}`), and decoding `User` throws
`DecodingError.keyNotFound`.

Commands (macOS 27.2.1 host, results identical between the two runners unless noted):
```
PACTSWIFT_SPIKE_SHAPE=<a|a2|b> swift test --skip-build --xunit-output ../s3-<shape>.xml
TEST_RUNNER_PACTSWIFT_SPIKE_SHAPE=<shape> xcodebuild test -scheme S3Tests-Package -destination 'platform=macOS' \
  -resultBundlePath ../s3-xc-<shape>.xcresult -skipPackagePluginValidation
xcrun xcresulttool get test-results tests --path ../s3-xc-<shape>.xcresult
```

`Test.cancel(_:sourceLocation:)` exists in Xcode 27.2's Testing (library version 2403, on `Test` only;
`Test.Case.cancel` does not exist and the call fell through to the deprecated completion overload).

### XCTest (`S3XC`)

| Body | (a) rethrow | (a′) | (b) current |
|---|---|---|---|
| `throw XCTSkip(...)` | **skipped** "Test skipped - skip from the body" | same as (a) | **failed**, 1 issue: `caught error: "the test body threw: XCTSkip(skippedTestContext: …, errorCode: 106)"` |
| `try XCTUnwrap(nil)` | failed, 1 issue: `XCTUnwrap failed: expected non-nil value…` (at the test's line) | same as (a) | failed, **2 issues**: the XCTUnwrap one + `caught error: "the test body threw: UnwrappingOptional(errorCode: 105, errorUserInfo: ["XCTestErrorUserInfoKeyShouldIgnore": true])"` |
| `throw CancellationError()` | failed, 1: `caught error: "CancellationError()"` | same as (a) | failed, 1: `caught error: "the test body threw: CancellationError()"` |
| `try Test.cancel(...)` (from XCTest) | **skipped** "Test skipped: Test.cancel from XCTest body" | same as (a) | failed, 1: `caught error: "the test body threw: SkipInfo(comment: …)"` |
| mismatch, then `DecodingError` | failed, 1: `caught error: "DecodingError.keyNotFound…"`; **mismatches not reported anywhere** | failed, 1: `the mock server did not receive the expected requests: request-not-found GET /wrong / missing-request GET /user / Then the test body threw: DecodingError.keyNotFound…` | failed, 1: `the test body threw: DecodingError.keyNotFound… The mock server had seen: request-not-found GET /wrong / missing-request GET /user` |
| `do/catch is BodyError` | caught `BodyError` unchanged | same | caught `PactError` ("the test body threw: BodyError…") |

The "caught error" issue of a thrown error is attributed by XCTest to `Sources/PactSwift/Pact.swift:93`
(the closing brace of `run`), not to the test's line, in every shape; XCTUnwrap and skips carry
the test's own line.

### Swift Testing (`S3ST`)

| Body | (a) | (a′) | (b) |
|---|---|---|---|
| `throw XCTSkip(...)` | failed, 1: `Caught error: XCTSkip(…)` (Swift Testing doesn't honour XCTSkip) | same | failed, 1: `Caught error: the test body threw: XCTSkip(…)` |
| `try #require(nil)` | failed, 1: `Expectation failed: x` | same | failed, **2 issues**: `Expectation failed: x` + `Caught error: the test body threw: ExpectationFailedError(…)` |
| `try Test.cancel(...)` | **cancelled** "cancel from the body" (xcresult: Skipped, "Test cancelled") | same | `swift test`: failed, 1: `Caught error: the test body threw: SkipInfo(…)`; xcodebuild: Failed with 2 messages (that issue + "Test cancelled") |
| `throw CancellationError()` | failed, 1: `Caught error: CancellationError()` | same | failed, 1: `Caught error: the test body threw: CancellationError()` |
| `#expect(throws: BodyError.self) { run { throw BodyError() } }` | **passes** | passes | fails: `expected error of type BodyError, but "the test body threw: …" of type PactError was thrown instead` |
| `#expect(throws: PactError.self) { same }` | fails: `expected error of type PactError, but "BodyError…" was thrown` | fails (same) | passes |
| mismatch, then `DecodingError` | failed, 1: `Caught error: DecodingError.keyNotFound…` (mismatches lost) | failed, 1: `Caught error: the mock server did not receive the expected requests: … Then the test body threw: DecodingError…` | failed, 1: `the test body threw: DecodingError… The mock server had seen: …` |
| `#expect(throws: DecodingError.self)` around that | passes (the contract mismatch goes unreported) | fails: `…of type PactError was thrown instead` | fails (same) |

Totals: XCTest — (a)/(a′) 2 skipped, 3 failures; (b) 6 failures (one test with 2 issues).
Swift Testing issues — (a) 5, (a′) 6, (b) 8.

Side observation (xcodebuild only, every shape, unrelated to the shapes): Thread Performance Checker
records a runtime warning on the first XCTest test that stops a server: "Thread running at
User-initiated quality-of-service class waiting on a lower QoS thread running at Default
quality-of-service class", at `Sources/PactFFI/MockServerHandle.swift:100`
(`pactffi_cleanup_mock_server` in `RunningServer.cleanUp`, stack `shutdown()` → `Pact.run` →
the XCTest method). XCTest methods run at user-initiated QoS; `PactCoreActor`'s documentation already
predicts this case ("a cleanup in such a job waits on a default-QoS worker from above default").

### Is `isolation:` still needed?

Variants added to the spike library (which builds with NonisolatedNonsendingByDefault): current
`run(_:isolation: = #isolation, _:)`; `runNoIso(_ interactions: [Interaction], _ body:)` (no
parameter, so `nonisolated(nonsending)` by the library's default); `runConcurrent` (same, marked
`@concurrent`). Callers in `spikes/s3/iso` (script `iso.sh`), each with a non-`Sendable` local
`Counter` captured and mutated by the body and read afterwards, in a client target with
NonisolatedNonsendingByDefault (OnLib) and one without (OffLib), Swift 6 mode, warnings as errors:

| Caller | `run` (isolation:) | `runNoIso` | `runConcurrent` |
|---|---|---|---|
| `@MainActor` func, body touches a `@MainActor` global | ✅ both | ✅ both | ❌ `sending value of non-Sendable type '(MockServer) async -> ()' risks causing data races` |
| actor method, body uses only the Counter | ✅ | ✅ | ✅ |
| actor method, body touches actor state | ✅ | ✅ | ❌ same error |
| actor method, Counter + actor state | ❌ `sending 'c' risks causing data races` | ❌ same | ❌ both errors |
| nonisolated async func | ✅ | ✅ | ✅ |

Results are identical with and without NonisolatedNonsendingByDefault in the client. **So the
parameter is no longer needed**: because the library itself is built with
NonisolatedNonsendingByDefault, a plain async `run` already inherits the caller's isolation, for
clients with or without the feature. The one failing case (non-Sendable local + actor state in one
body) fails equally with `isolation:`. One API consequence: without the labelled `isolation:`
between them, the variadic form `run(_ interactions: Interaction..., _ body:)` does not compile
(`a parameter following a variadic parameter requires a label`): the body needs a label (trailing
closure syntax still works) or the variadic overload goes.

## S1: trusting the `.https` mock server

Probe: `spikes/s1/S1TrustTests.swift`, added as `Tests/PactSwiftTests/Spike/` on a local branch off
`0b2a8b5` (it reads `RunningServer.tlsCACertificate()`, which is package API). Runs:
`swift test --filter S1Trust` on macOS 27.2.1, and
`xcodebuild test -scheme PactSwift -destination "platform=iOS Simulator,id=<udid>" -only-testing:PactSwiftTests/S1Trust`
on a new "S1 Spike iPhone Duo" simulator, iOS 27.1 (24A94425) — the only installed runtime, whose
only iPhone device type is iPhone Duo (`iPhone-18-Pro` → "Incompatible device"). Default ATS
(no Info.plist keys) on both. Results are the same on both platforms.

**What the server presents:** one self-signed certificate, `CN=rcgen self signed cert`, issuer = subject,
SAN `DNS:localhost` only (no IP SAN), ECDSA P-256 / SHA-256, valid 1975-01-01 → 4096-01-01, no
EKU/key-usage/basic-constraints. **A new certificate per mock server**: two servers in one process
present different leaves, and so do separate processes. `pactffi_get_tls_ca_certificate()`
(`RunningServer.tlsCACertificate()`, documented in `MockServerHandle.swift` as "the PEM certificate that
signs the https mock servers") returns a *different*, unrelated self-signed certificate
(`CN=localhost, O=Pactflow, …`, valid 2020-02-24 → **2030-02-21**, no extensions);
`openssl verify -CAfile core-ca.pem leaf` → `error 18 at 0 depth lookup: self-signed certificate`.
That doc comment is wrong for pact-ffi 0.5.13.

| Set-up | Result |
|---|---|
| (a) `https://127.0.0.1:<port>`, URLSession delegate forwarding to `acceptsMockServerTrust(challenge, port:)` (server-trust method, host `127.0.0.1`, `space.port == port`, returns `URLCredential(trust:)`) | **200** (macOS and iOS sim). The challenge arrives with host `127.0.0.1` and the server's port. |
| no delegate | `NSURLErrorDomain -1202` "The certificate for this server is invalid…" (`-9813` in the sim log) |
| (a) delegate for a different port | `-1202` (falls back to default handling, as intended) |
| (b) `https://localhost:<port>`, `SecPolicyCreateSSL(true, "localhost")`, anchor = the leaf from the challenge's own chain, anchors-only | `SecTrustEvaluateWithError` → **true**, request **200**. Apple's server-certificate rules (validity length, EKU) are not applied to a custom anchor. |
| (b) same, host `127.0.0.1` | false, `-67602` "SSL hostname does not match name(s) in certificate" (no IP SAN) |
| (b) anchor = the core's CA certificate, host `localhost` | false, `-67843` "Root is not trusted" |
| (b) anchor = core CA, host `127.0.0.1` | false, `-67843` "hostname does not match …, Root is not trusted" |

Since the leaf changes with every server and the core's CA does not sign it, (b) only works by taking the
leaf from the handshake being evaluated, i.e. trust-on-first-use, which is no stronger than (a); PactSwift has no
FFI to obtain the leaf beforehand. **(a) is the only set-up PactSwift can offer**, and it needs nothing from the
core.

**(c) localhost resolution:** `getaddrinfo("localhost", AF_UNSPEC)` returns `127.0.0.1` first, then `::1`, on
both. The server binds `127.0.0.1` only. `http://localhost:<port>` still answers 200 (macOS 2.7 ms). On the
iOS simulator, Network.framework also tried `::1` (5 `nw_endpoint_flow_failed_with_error [… ::1.<port> …
interface: lo0]` lines in the log) before succeeding over IPv4, taking 1.2 s for that request (first
requests on the sim were ~0.5–1.5 s in all cases, so the cost of the `::1` attempt isn't separable here).

## S4: regex matchers and generator patterns

Sources: `spikes/s4/` (`RegexMatchProbe.swift` added to `Sources/PactFFI` on a local branch off `0b2a8b5`, plus
`S4RegexTests.swift` in `Tests/PactFFITests/Spike` and `S4RegexRequestTests.swift` in
`Tests/PactSwiftTests/Spike`). Run: `swift test --filter S4` on macOS 27.2.1.

**(1) Exports.** `nm -gU` on each slice of the pinned `pact-ffi-0.5.13-1` xcframework
(`.build/artifacts/repo/CPactFFI/PactFFI.xcframework/<slice>/libpact_ffi.a`): all three are exported (`T`) in
`macos-arm64`, `ios-arm64` and `ios-arm64-simulator`:
`_pactffi_parse_matcher_definition`, `_pactffi_matcher_definition_error`, `_pactffi_matches_string_value`
(e.g. macos-arm64 at `0x93bec`, `0x7867c`, `0x7ba48`).

**(2) Substring or full match? Full match**, through both paths.

Probe (`matching(regex, '<p>', '<example>')` → `pactffi_matcher_definition_iter` → `pactffi_matches_string_value`):

| Pattern | Matches | Rejected (core message) |
|---|---|---|
| `\d+` | `123` | `abc123def`, `123abc`, `abc` — "Expected 'abc123def' to match '\d+'" |
| `^\d+$` | `123` | `abc123def` |
| `[a-z]+` | `abc` | `ABCxyzDEF`, `ABC` |
| `/users/\d+` | `/users/42` | `/api/users/42/extra`, `/users/x` |
| `foo\|bar` | `foo` | `xbarx`, `foobar` (so the whole alternation is anchored, not each branch) |

Real mock server (`path: .regex(#"/users/\d+"#, example: "/users/1")`): `GET /users/42` → 200, run verified;
`GET /api/users/42/extra` and `GET /users/42abc` → 500, run throws `verificationFailed`
(`request-not-found GET /api/users/42/extra`, `missing-request GET /users/1`). Header
`X-Thing: .regex("abc", example: "abc")`: `abc` → 200; `xxabcxx` → 500, `HeaderMismatch for 'X-Thing': expected
abc, got xxabcxx (… Expected 'xxabcxx' to match 'abc')`.

**(3) Generator patterns in a macOS exit test** (`#expect(processExitsWith: .success)`, logging bootstrapped in
the child): **neither aborts; the core rejects both** at parse time, and `RegexExample.generate(matching:)`
returns nil (exit code `EXIT_SUCCESS`). `mayProduceNUL` returns false for both, so they reached the core:
```
pactffi_generate_regex_value failed for '[^\x01-\xFF]': … is not a valid regular expression - regex parse error:
    [^\x01-\xFF]
           ^^^^
error: pattern can match invalid UTF-8
pactffi_generate_regex_value failed for '[^[:^cntrl:]]': … regex parse error:
    [^[:^cntrl:]]
      ^^^^^^^^^^
error: pattern can match invalid UTF-8
```
The parser rejects any piece that can match a byte ≥ 0x80 (UTF-8 mode, Unicode off) *before* simplifying the
class, even when the final class is NUL-only or ASCII. Further attempts to reach NUL without spelling it out, all
called through `generateWithoutNULCheck` in exit tests, all rejected without abort (`mayProduceNUL` false for each):
`[[:^graph:]]`, `(?s-u:.)`, `[^\x01-\x7F]`, `[[:^print:]&&[\t-\r]]`, `[[:^print:]&&[^[:^ascii:]]]`,
`[\t-\r[:^print:]--[\x01-\x7F]]` → "pattern can match invalid UTF-8"; `\p{Cc}` → "Unicode not allowed here".
So with Unicode off, NUL seems reachable only through the forms `mayProduceNUL` already flags
(`\x00`-style escapes, `[:cntrl:]`, `[:ascii:]`, `(?u)`/`(?x)`).

## S2: several processes writing one pact file

Run by a sub-agent of this session; its report follows unchanged (headings demoted). The sample package and scripts are under `$TMPDIR/pactswift-spikes/s2` on the Mac, not in this branch. Disk note: the Mac's data volume briefly ran out of space during S2 (see below); it had 45 GiB free afterwards.


Date: 2026-12-02. Machine: the maintainer's Mac, macOS 27.2 arm64, 10 cores.
Toolchain: Xcode 27.2 (27B52), Apple Swift 6.4.2 (swiftlang-6.4.2.1.9). PactSwift `main` at `0b2a8b5`, cloned
unmodified into `$TMPDIR/pactswift-spikes/s2/PactSwift`.
Simulator: own device "S2 Spike iPhone Duo" (type iPhone Duo, runtime iOS 27.1 `24A94425`, the only iPhone type that
runtime supports here), created with `xcrun simctl create` and deleted at the end. (An iOS 27.2 runtime was also listed
by `simctl list runtimes -v` during the spike; not used.)

### Sample package

`$TMPDIR/pactswift-spikes/s2/Sample` (= `/var/folders/9s/9phcmhp972x2bjt9fyf5zfv80000gn/T/pactswift-spikes/s2/Sample`),
swift-tools-version 6.4, iOS 17 / macOS 14, PactSwift by path.

- `Tests/S2Tests/XC1..XC4.swift`: 4 XCTest classes x 5 tests. `ST1..ST4.swift`: 4 Swift Testing suites x 5 tests.
- `Tests/S2Tests/Support.swift`: every test calls `exercise(suite:test:kind:)`, which does four `Pact.run`s, one per
  configuration, each with one interaction described `"<suite> t<n> s<session>"` (unique per test and per session),
  sending a real `URLSession` request to `server.baseURL`:
  - consumer `merge-src`: `.merge`, directory `Tests/S2Tests/pacts` (from `#filePath`)
  - consumer `reset-src`: `.resetOnFirstWrite`, same directory
  - consumer `merge-tmp`: `.merge`, `FileManager.default.temporaryDirectory/s2-pacts`
  - consumer `reset-tmp`: `.resetOnFirstWrite`, same tmp directory
  Provider is `api`. **Expected per file per session: 40 interactions.** Because the session number is in the
  description, a file after session 2 that kept session 1's interactions shows 80 (stale ones survived).
- It also dumps each process's environment/pid/ppid/start time and ancestors (`shared/env/<session>/<pid>.json`), logs
  which pid ran which test (`shared/runs.jsonl`), copies the tmp-dir pact files after each test
  (`shared/tmpcopies/<session>/<pid>-*.json`, the per-process view, since simulator clones are deleted), and runs the
  lock-file prototype (`shared/lock-verdicts.jsonl`).
- Extra schemes for step 3: `S2Plan.xctestplan` / `S2PlanParallel.xctestplan` and
  `.swiftpm/xcode/xcshareddata/xcschemes/S2Plan*.xcscheme`.
- Driver scripts: `$TMPDIR/pactswift-spikes/s2/scripts/` (`session.sh` runs one session under
  `/usr/bin/timeout -k 30 900`, snapshots and counts; `clean.sh` deletes the pact dirs; `count.py`). Logs in
  `s2/logs/`, per-session snapshots in `s2/snapshots/`. No run hit the 15 min timeout (longest: 46 s).

### Commands (run from `Sample/`; `clean.sh` only before session 1 of each runner)

```
# (a) SwiftPM
swift test --parallel                       # sessions swifttest-1, swifttest-2 (default --num-workers)
swift test --parallel --num-workers 20      # stress1..5 (5 fresh single sessions, contention check)
swift test                                  # serial-1 (no --parallel, baseline)
# (b) xcodebuild macOS (auto-generated package scheme S2Sample)
xcodebuild test -scheme S2Sample -destination 'platform=macOS' -parallel-testing-enabled YES -derivedDataPath ../dd-mac   # xcmac-1, xcmac-2
xcodebuild test -scheme S2Sample -destination 'platform=macOS' -derivedDataPath ../dd-mac                                  # xcmacdefault-1
xcodebuild test -scheme S2Plan         -destination 'platform=macOS' ...   # xcmacplan-1 (template test plan, no parallelizable key)
xcodebuild test -scheme S2PlanParallel -destination 'platform=macOS' ...   # xcmacplanpar-1 ("parallelizable": true)
# (c) xcodebuild iOS simulator (device shut down before each run unless noted)
xcodebuild test -scheme S2Sample -destination "platform=iOS Simulator,id=<S2 device>" -parallel-testing-enabled YES -parallel-testing-worker-count 4 -derivedDataPath ../dd-ios   # xcios-1, xcios-2
xcodebuild test ... -parallel-testing-enabled YES (default worker count)   # xcios-3 (continues after xcios-2, no clean)
xcodebuild test ... (no parallel flag)                                      # xciosdefault-1, xciosdefault-2
xcrun simctl boot <S2 device>; xcodebuild test ... (no parallel flag)       # xciosbooted-1 (simulator kept booted)
```

### Results: interactions per pact file (expected 40 per session)

`src` = directory from `#filePath`; `tmp` = `temporaryDirectory`. "s1+s2" = interactions of both sessions present.

| Runner | Session | merge-src | reset-src | merge-tmp | reset-tmp | Processes (suites) |
|---|---|---|---|---|---|---|
| `swift test --parallel` | 1 | 40 | **20** (ST only) | 40 | **20** (ST only) | 20 xctest procs (1 per XCTest test) + 1 swiftpm-testing-helper (all ST) |
| `swift test --parallel` | 2 | 80 (s1+s2) | **20** (s2 ST only) | 80 (s1+s2) | **20** | same shape |
| `swift test --parallel --num-workers 20` | x5 fresh | 40 each | **20** each | 40 each | **20** each | same shape |
| `swift test` (not parallel) | 1 | 40 | **20** (ST only) | 40 | **20** | 1 xctest (all XC) then 1 swiftpm-testing-helper (all ST) |
| xcodebuild macOS, `-parallel-testing-enabled YES` | 1 | 40 | **36** | 40 | **36** | 4 xctest (1 per XC class) + 1 (all ST suites), concurrent |
| same | 2 | 80 (s1+s2) | **36** (s2) | 80 (s1+s2) | **36** | same |
| xcodebuild macOS, no flag (package scheme) | 1 | 40 | 40 | 40 | 40 | 1 process, everything |
| xcodebuild macOS, template test plan | 1 | 40 | 40 | 40 | 40 | 1 process |
| xcodebuild macOS, plan `"parallelizable": true` | 1 | 40 | **17** | 40 | **17** | 4 (1 per XC class) + 1 (all ST) |
| xcodebuild iOS sim, parallel, 4 workers | 1 | 40 | **20** (ST only) | clone deleted; per-proc view: 40 / **20** | | 1 clone; 2 sequential procs (all XC, then all ST) |
| same | 2 | 80 (s1+s2) | **20** | clone deleted; per-proc view: 40 / **20** | | 1 clone; 4 procs (XC1+XC3, XC2, XC4, all ST), 3 concurrent |
| xcodebuild iOS sim, parallel, default workers | 3 | 120 (s1+s2+s3) | 40 | clone deleted; view 40 / 40 | | 1 clone, 1 proc |
| xcodebuild iOS sim, no flag | 1 | 40 | 40 | 40 | 40 | original device, 1 proc |
| same | 2 | 80 (s1+s2) | 40 | 40 (s2 only) | 40 | 1 proc; sim tmp wiped by reboot |
| xcodebuild iOS sim kept booted, no flag | 1 | 40 | 40 | 40 | 40 | 1 proc |

Session 2 of the kept-booted run failed: the Mac's data volume ran out of space (`No space left on device (os error 28)`
from the Pact core's write, ~400 MB free, mostly not this spike's files). I stopped that run and removed my build
directories (`dd-mac`, `dd-ios`, `Sample/.build`); its env/pid records are still valid and used below.

### Where interactions are lost

1. **`.merge` never lost an interaction**, in any runner, including 5 stress sessions with 20 concurrent `xctest`
   workers and up to 4 concurrent processes under xcodebuild. The Pact core's merge write held up against
   concurrent writers. (A plain `copyItem` of the file mid-write sometimes read an empty file, so the core truncates
   then writes; readers that don't go through the core can see a partial file.) Its cost is the expected one: stale
   interactions from earlier sessions survive (80 after session 2, 120 after 3) unless the directory is deleted first.
2. **`.resetOnFirstWrite` loses interactions whenever a session uses more than one process**, because each process
   resets once:
   - `swift test`, **even without `--parallel`**: XCTest tests run in `xctest`, Swift Testing in a separate
     `swiftpm-testing-helper` afterwards, which resets and wipes all 20 XCTest interactions. With `--parallel` each
     XCTest *test* gets its own process, each resetting.
   - xcodebuild parallel (macOS, or a plan with `parallelizable`): one process per XCTest class runs concurrently;
     each first write resets the file and wipes whatever others wrote before it (lost 4 and 23 in the two runs; the
     exact loss depends on timing).
   - iOS simulator parallel: Xcode 27.2 ran 1 to 4 runner processes in **one clone**, sometimes sequentially; the
     loss ranged from 0 (1 process) to 20.
   - It never leaks stale interactions across sessions when the last writer resets, which is its point.
3. **`temporaryDirectory` on the simulator loses the file entirely**: with parallel testing the runners live in a
   clone under `~/Library/Developer/XCTestDevices/<clone>/data/tmp`, deleted after the run; without parallel the
   device's tmp is wiped when xcodebuild reboots the device. Only `#filePath` directories survive (the simulator
   writes the host path fine). On macOS, `temporaryDirectory` is the shared host `$TMPDIR` and behaves like `src`.

### Environment / process findings (step 4)

- **No environment variable is shared by all runners of one session and different across sessions.**
  - `XCTestSessionIdentifier` (UUID) is **per runner process**, not per session: every parallel worker had its own.
    Absent under `swift test`.
  - `XCODE_SCHEME_NAME`, `XCODE_TEST_PLAN_NAME`: same for all runners, but the same across sessions too.
  - `LLVM_PROFILE_FILE` / `__XPC_LLVM_PROFILE_FILE` (xcodebuild): `<UUID>-<xcodebuild pid>-<hex>/<UUID>-%p%c.profraw`;
    the UUIDs differ per worker, but the embedded xcodebuild pid is per session (a weak, undocumented signal).
  - Simulator: `SIMULATOR_UDID` / `RUN_DESTINATION_DEVICE_UDID` / `HOME` / `TMPDIR` identify the clone (new per
    session when cloned, but the same device across sessions when not cloned). `SIMULATOR_BOOT_TIME` changes per boot.
  - `swift test` sets only `SWIFT_TESTING_ENABLED=0` (xctest) and `SWIFT_TESTING_XCTEST_INTEROP_MODE`, nothing
    session-like.
- **The parent process is the shared identity, but only for host processes**:
  - `swift test`: every runner's parent is `swift-package` (the `swift test` process), new pid per session.
  - xcodebuild macOS: every `xctest` agent's parent is `xcodebuild`, new per session.
  - iOS simulator: the parent is the device's `launchd_sim` (and the ancestor chain stops there). A fresh clone or a
    freshly booted device gives a new one per session, but **a simulator kept booted keeps the same `launchd_sim`
    (pid 20932, same start time) across sessions**, and separate clones would have different ones within a session.
- **Swift Testing suites are never spread across processes**: in every runner all 4 suites ran in one process (the
  helper under `swift test`, one runner under xcodebuild), parallel inside it. Only XCTest is distributed: per test
  under `swift test --parallel`, per class under xcodebuild (on the simulator sometimes several classes per runner).
- Under xcodebuild, XCTest and Swift Testing share a process when not parallel; under `swift test` they never do.
- Details per pid: `s2/shared/env/<session>/<pid>.json` and `s2/shared/runs.jsonl`.

### Default parallel testing in Xcode 27.2 (step 3)

- `xcodebuild -showTestPlans -scheme S2Sample` for the SwiftPM package lists an implicit plan `S2Sample` (no file).
  `xcodebuild test` with it and no flag ran **everything in one process (serial)** on macOS and on the simulator, on
  the original device (no clone).
- Xcode's "Test Plan" file template
  (`Xcode.app/Contents/Developer/Library/Xcode/Templates/File Templates/MultiPlatform/Test/Test Plan.xctemplate`)
  has no `parallelizable` key (only `testInteropMode: complete`, `testTimeoutsEnabled: true`); a plan made from it
  with the test target added and no key also ran serially. Adding `"parallelizable": true` to the target made it
  parallel without any command-line flag. No template in Xcode.app mentions `parallelizable`.
- Not checked: what Xcode's GUI writes when a target is added to a plan or a new app project's scheme is created
  (the "Execute in parallel" checkbox); that's not reachable from the command line here.

### Lock-file prototype (step 5)

`lockProbe` in `Support.swift`: once per process and pact file, under `flock`, reads `<pact>.json.lock` (one JSON line
per writer: pid, ppid, grandparent pid, process start time, parent start time, `XCTestSessionIdentifier`),
classifies every entry, logs the verdict with the entry's true session, then appends its own entry. Evaluated against
the true session labels (sibling = same session):

| Rule | Result |
|---|---|
| pid alive with the same start time (`kill(pid,0)` + `sysctl KERN_PROC_PID p_starttime`) | Never called a stale entry a sibling, but **missed many siblings**: 1073 of 1680 under `swift test --parallel` and 89-363 of 840 per stress run, because finished per-test `xctest` processes are dead while their session goes on; 14 of 28 on the simulator. |
| same parent pid and the parent alive with the same start time | **Correct in every host run** (swift test, serial and parallel; xcodebuild macOS; fresh clone/boot on the simulator): 0 errors over ~3,500 judgements. **Wrong on a kept-booted simulator**: session 2's runner judged session 1's entry a live sibling (same `launchd_sim`, alive, same start). Would also split siblings across clones if xcodebuild used several. |
| same `XCTestSessionIdentifier` | Useless: per process, so it called every sibling stale. |

So a writer could detect "another process of this run" via the parent (pid + start time) for `swift test` and
xcodebuild on macOS, but not reliably on the simulator, where the parent is `launchd_sim`. Liveness of the writer
itself can't tell siblings apart from stale leftovers.
