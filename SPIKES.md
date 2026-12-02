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
