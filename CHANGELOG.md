# 2.0.0 (unreleased)
* Built on Pact core 0.5.14 with one PactSwift patch: the zone-offset hours of `pact_models` (`time_utils.rs`). THIRD_PARTY_NOTICES and the release notes of the core list the patch.
* Fixed since 2.0.0-beta.1: a date or time with an offset of 12 hours or more (New Zealand, Fiji, Tonga, Samoa, Kiribati) no longer fails the core's matcher. This holds for a value that the app under test sends to the mock server, for a value that a provider returns to `PactSwiftVerifier`, and for a value that the core generates on a machine in such a zone. Offsets from -12:00 to +14:00 work with PactSwift's core. A provider that another Rust-core verifier (`pact_verifier_cli`, other wrappers of the FFI library, up to at least libpact_ffi 0.5.14) checks still rejects them until upstream fixes `pact_models`.
* Fixed since 2.0.0-beta.1: the core publishes the result of a pact only when every interaction of that pact was verified. A verification with a `.noState`, `.states` or `.descriptions` filter that leaves out an interaction of a pact no longer publishes a result for that pact, and the core writes a warning into the report's `output`. `.consumers` and a filter that selects every interaction still publish. For a verification that is not published, the output now shows the broker's notice for a passed run when no interaction failed, pending ones included, and the failed-run notice otherwise. 2.0.0-beta.1 had them the wrong way round.
* Breaking: `randomString(regex:)` is `randomString(regex:example:)`: the example in the pact file is yours, because the Pact core can only generate a random one. The example must match the pattern as a whole, as for `.regex(_:example:)`; under `verification: .exactExample` it is checked, as written, when Oniguruma can compile the pattern. The pattern is still checked by generating a value with the Pact core, so a pattern that it cannot generate from, or that can produce a NUL character, still throws `PactError.invalidInteraction`. By default the generated value is checked against the pattern as a whole too, so a pattern whose generated values do not all match it (such as `v1|v10`) can throw on some runs: anchor it or reorder it. See MIGRATION.md, "Matchers and generators".
* Breaking: A generator function (`randomInt` … `dateTimeExpression`) at the request path, also inside a matcher, throws `PactError.invalidInteraction` naming it. The mock server matched the path by equality on its example, and the provider was sent a newly generated path, so the interaction could not pass both sides. Use `.regex(_:example:)` for a path your client builds, or `.fromProviderState(_:example:)` when the provider supplies the value. See MIGRATION.md, "New checks before a run".
* Breaking: A `?` or `#` in a plain request path, in the example of a matcher at the path, or in a `fromProviderState` expression that holds `${`, throws `PactError.invalidInteraction`. So does a space, a control character or non-ASCII text in a plain path or in the example of a matcher at the path; the message gives the percent-encoded spelling. The path is matched exactly as sent, so a `?` never started a query and a `#` was never sent by a client: such a test could not pass, or passed against a pact that no client matches. Give query parameters as `query:`; `%3F` and `%23` stay allowed. Some existing tests are meant to fail with this check. See MIGRATION.md, "New checks before a run".
* Breaking: A request or response header name that is not an RFC 9110 token (only letters, digits and ``!#$%&'*+-.^_`|~`` are allowed), and a control character other than tab in a header value (a plain value, or the example of a matcher or generator), throw `PactError.invalidInteraction`. Such a header cannot cross HTTP, so a test that used one could not describe a real client. Tabs stay allowed, non-ASCII text in a value is not rejected (the Pact core answers a request header value with non-ASCII bytes with 500), and query values are not checked. Some existing tests are meant to fail with this check. See MIGRATION.md, "New checks before a run".
* Generators write a fixed example into the pact file (for example `00000000-0000-4000-8000-000000000000` for `randomUUID()` and 2000-02-03T16:05:06Z for the date generators), so the file, and the pact version a Pact Broker records, changes only when the contract does. The Pact core still generates a fresh value at run time, so tests behave as before. The README lists every example. Upgrading changes the examples in existing pact files once.
* Fixed since 2.0.0-beta.1: printing a `PactBroker`, `PactBroker.SimpleAuth`, `PactBroker.APIToken` or `ProviderVerifier.Options`, with `print`, `dump`, string interpolation or a failed test assertion, no longer shows the broker password or token: it shows `<redacted>`. At `PACT_LOG_LEVEL=debug` or `trace` the Pact core itself still logs the first four characters and the length of the secret (see the README section "Logging").
* Breaking: The verifier checks every URL before the run, and no `invalidOptions` or `invalidPact` message prints a URL or any part of one, its scheme included. The Pact core's own output, which `verificationFailed` and `coreFailure` carry, can still name a broker or pact URL, so do not put a secret in the path or query of a URL. Every verifier URL with a user name or password throws `invalidOptions`: the provider URL (the core never sent them), the broker URL (pass them as `PactBroker(auth:)`), each `.urls` URL and `stateChangeURL`, and `PactBroker.VerificationResults(buildURL:)` (they would be published to the broker). Before, the Pact core may have sent the user name and password of a `.urls` or state change URL as basic authentication; fetch such pacts from a `.broker` source with `PactBroker(auth:)`. The broker URL, `stateChangeURL`, each `.urls` URL and the build URL must use `http` or `https` and have a host; before, such a URL reached the Pact core and failed there. The provider URL's messages now name the wrong part (no host, an IPv6 host, a query, a fragment, another port) instead of printing the URL, and the messages about the file URLs of a `.files` or `.directories` source, or of `Pact`'s directory, no longer name a scheme or host. See MIGRATION.md, "Provider verification".
* Breaking: Every payload of `PactError` and `ProviderVerifier.VerificationError` is a struct, so a case can gain properties in 2.x without a break: `PactError.invalidPact(InvalidPact)` (`reason`), `invalidInteraction(InvalidInteraction)` (`interactionDescription` and `reason`), `serverStartFailed(StartFailure)`, `verificationFailed(VerificationFailure)` (`mismatches` and `bodyError`), `pactFileWriteFailed(WriteFailure)` and `coreFailure(CoreFailure)` (`message`), and `VerificationError.invalidOptions(InvalidOptions)` (`reason`), `verificationFailed(VerificationReport)` and `coreFailure(CoreFailure)`. Write `catch PactError.serverStartFailed(let failure)` and read `failure.code`; a pattern without values, such as `catch PactError.serverStartFailed`, and code that reads only `description` or `localizedDescription`, compile unchanged, and every message text is unchanged. The start and write messages no longer repeat their own header, and a start failure names the usual causes of its code: App Sandbox network entitlements or open files for -3, an earlier panic of the core for -4. `PactError.Mismatch.Kind.unknown(String)` keeps its raw text, and the `PactsSource` and `FilterPacts` cases keep their arrays: they are inputs, not error payloads. See MIGRATION.md, "Errors and failures". See MIGRATION.md, "From 2.0.0-beta.1".
* Breaking: A verification for which the Pact core returns success but whose JSON report PactSwift cannot read throws `VerificationError.coreFailure` (code 0, with the verifier's output), instead of passing: it could have verified nothing, which the zero-interaction check exists to catch. With the pinned core the report always reads; this protects against a core upgrade that changes its shape. `VerificationReport.passed` is false for such a report. The docs of `verify` and `passed` now say that a passed run can hold failed pending interactions. See MIGRATION.md, "Provider verification".
* Breaking: `includes(_:combine: .and, generate:)` throws `PactError.invalidInteraction` when the example does not contain every value, byte for byte as the Pact core compares (in a list header such as `Accept`, each element), because the core's matcher would reject its own example. `includes(_:combine: .or)` is checked against its expression also without `generate:`. Such a pact passed its consumer test before, with an example that its own matcher rejects (the provider could never return it), and now throws. See MIGRATION.md, "New checks before a run".
* The documentation of `dateTimeExpression(_:format:)` says that PactSwift cannot check the expression before the run: with a mistyped expression the Pact core keeps the example and only logs a warning.
* Breaking: A `.files` or `.directories` source that holds a pact declaring a Pact plugin throws `invalidOptions` before the run, unless `ProviderVerifier.Options(allowPlugins: true)`: the Pact core would otherwise download the plugin from the Pact Foundation's index and run it. Pacts from a broker or a URL cannot be checked before the core fetches them, so `allowPlugins` has no effect for `.broker` and `.urls` (see SECURITY.md); a 2.x minor release may extend it to them once the core can refuse plugins. See MIGRATION.md, "Pact sources".
* CI compiles and runs a client in the Swift 5 language mode and one with `MainActor` default isolation against the public API, besides the Swift 6 client.
* A mock server that does not start says why: `PactError.StartFailure.coreReason` holds the reason that the Pact core logged, for example `Address already in use (os error 48)`, and the message shows it. To read it, PactSwift keeps the core's ERROR lines in the core's in-memory log buffer, next to the stderr log, and empties it in three ways: a mock server's lines at its cleanup, a verification's lines after the verification, and the lines logged outside both, which go to a shared "global" buffer, only when a mock server starts (in a process that only verifies they stay until the process exits, a few lines at most). It is nil when the host app installed its own logger before PactSwift's first call into the core.
* Breaking: `ProviderVerifier.verify(options:)` is `async throws` and no longer declares `VerificationError` as its error type, and `VerificationError.cancelled` is removed: a task cancelled before the run started throws `CancellationError`. A `do throws(ProviderVerifier.VerificationError)` around `verify` no longer compiles; use `do { … } catch let error as ProviderVerifier.VerificationError { … } catch is CancellationError { … }`, and drop `case .cancelled` from a `switch`. See MIGRATION.md, "From 2.0.0-beta.1". See MIGRATION.md, "Provider verification".
* Breaking: `ProviderVerifier.Provider` takes its port from its URL. `Provider(name:url:port:)` has a required `url` and an optional `port: UInt16?`, and `Provider(name:port:)` has `port: UInt16`, so a provider with neither a URL nor a port does not compile, and an `Int` port needs a conversion such as `UInt16(exactly: port)`. A URL with a port uses it; a URL without one uses `port`, else 80 for `http` and 443 for `https`. A `port` that differs from the URL's port, a port 0 and a URL port outside 1 to 65535 throw `invalidOptions`; the message names `port` and never the URL's port. See MIGRATION.md, "From 2.0.0-beta.1".
* Breaking: `PactBroker(auth:)` is optional and defaults to nil, for a broker without authentication: the Pact core sends no `Authorization` header. Every existing call compiles unchanged; only a reference to the initialiser as a function value changes type. See MIGRATION.md, "From 2.0.0-beta.1".
* Breaking: Nine small public types are nested in the type they belong to, with no typealias at the old name: `HTTPMethod` is `Interaction.Method`, `ProviderState` is `Interaction.ProviderState`, `Transport` is `Pact.Transport`, `UUIDFormat` is `PactValue.UUIDFormat`, `GeneratorVerification` is `PactValue.GeneratorVerification`, `Mismatch` is `PactError.Mismatch`, `MockServerTrustDelegate` is `MockServer.TrustDelegate`, `ConsumerVersionSelector` is `PactBroker.ConsumerVersionSelector` and `WIPPacts` is `PactBroker.WIPPacts`. Only the spelling of a type name changes: the cases and functions are the same, and `.get`, `.https` or `.mainBranch()` still work where the type is inferred. The enums among them stay `@nonexhaustive`. `Interaction.Method` no longer clashes with Alamofire's `HTTPMethod`. See MIGRATION.md, "From 2.0.0-beta.1".
# 2.0.0-beta.1
* Built on Pact core 0.5.13. THIRD_PARTY_NOTICES lists the licences of the Rust crates it is built from.
* Known issue: the Pact core 0.5.13 reads time-zone offsets only up to 11 hours. On a machine at UTC+12 or more, for example New Zealand all year, a generated date or time whose format has `Z`, `X` or `x` fails the core's own matcher, and the test fails. Run such tests at a smaller offset, for example with `TZ=UTC` (`TEST_RUNNER_TZ=UTC` for `xcodebuild`).
* Known issue: with the Pact core 0.5.13, a verification that publishes its results and has a `filter:` of `.noState`, `.states` or `.descriptions` publishes them although it verified only some of the interactions, so the broker records a result for the whole pact. Publish only from a run without such a filter. The Pact core 0.5.14 and later skip publishing when a filter left out interactions, and a later PactSwift release moves to it.
* `Package.swift` uses a local Pact core from `PACTSWIFT_FFI_PATH` only in a PactSwift clone with a locally built core; a build that resolves PactSwift by URL always uses the released, checksummed core.
* Calls that start, query, write or stop mock servers run on one serial executor at default QoS, so many parallel `Pact.run`s do not hold up Swift's cooperative thread pool. A run's mock server is stopped and removed from the Pact core before `run` returns or throws.
* The Pact core's anonymous usage tracking is off: at its first call into the core, PactSwift sets `PACT_DO_NOT_TRACK=true` in the test process, unless the value the core reads (`PACT_DO_NOT_TRACK`, or `pact_do_not_track` when the upper-case name is not set) is `true` or `false` already. Set `PACT_DO_NOT_TRACK=false`, or `pact_do_not_track=false` when `PACT_DO_NOT_TRACK` is not set, to let the core send its usage event (see the README section "Usage tracking").
* Breaking: PactSwift 2.0 needs Xcode 27.2 or later (PactSwift is built in Swift 6 language mode; a client needs the Swift 6.4 tools only), iOS 17 or macOS 14 or later, and arm64. 1.x supported iOS 12, macOS 10.13 and tvOS 12. Intel Macs, x86_64 simulators, Linux and tvOS are not supported: a simulator build that includes x86_64 fails to link, so build with `ARCHS=arm64`. See MIGRATION.md, "Requirements".
* Breaking: PactSwift is a rewrite in Swift 6, distributed as one SwiftPM package with the products `PactSwift` and `PactSwiftVerifier` (internal targets `CPactFFI`, a binary target of the Pact core, and `PactFFI`). The Xcode project, Carthage and the XCFramework distribution are gone, and the package depends on no other package. The 1.x dependency on `PactSwiftServer` goes. The package URL is `https://github.com/nmcc24/PactSwift`, and its identity `pactswift` is the same as upstream's 1.x, so remove the 1.x dependency before you add 2.0. Provider verification is the separate product `PactSwiftVerifier`; in 1.x it was part of `PactSwift`. See MIGRATION.md, "Installation and products".
* Breaking: `MockService(consumer:provider:scheme:writePactTo:merge:)` is replaced by `Pact(consumer:provider:directory:transport:)`. `directory:` is required and must be an absolute file URL: `PACT_OUTPUT_DIR` is not read any more, and the default directories (`~/Documents` on macOS, where a sandboxed app always used its container's Documents folder, and `/tmp/pacts` on iOS and tvOS) are gone. `scheme: .standard` and `.secure` become `transport: .http` and `.https`. A `Pact` value replaces the `MockService` that a test class shared in a `static var`; interactions are passed to `run`. See MIGRATION.md, "From MockService to Pact".
* Breaking: An interaction is a value. `mockService.uponReceiving("…")` becomes `Interaction("…")`, and each builder returns a changed copy that you must keep and pass to `run`. `ProviderState(description:params:)` with `[String: String]` becomes `ProviderState(_:params:)` with `[String: PactValue]`, and a matcher or generator there throws. `PactHTTPMethod` becomes `HTTPMethod` (`.GET` becomes `.get`). `withRequest` and `willRespondWith` take `PactValue`s instead of `Any`, and `PactPathParameter` is gone. See MIGRATION.md, "Interactions".
* Breaking: `MockService.run` in both of its 1.x forms is replaced by `try await Pact.run(_:body:)`, whose body receives a `MockServer` (`baseURL`, `port`, `transport`) and whose result is what the body returns. The `verify:`, `file:`, `line:` and `timeout:` parameters are gone (use `.timeLimit`, or `executionTimeAllowance` with test timeouts enabled), there is no start retry, and the body runs in the caller's isolation (`@MainActor`, an actor, or none). A body that you pass as an argument needs the label `body:`; a trailing closure is written as before. See MIGRATION.md, "Running a test".
* Breaking: The completion-handler `run` differs from 1.x's `run { baseURL, done in }`: it is `async`, `baseURL` is a `URL`, a `done` that is not called within `timeout` (10 seconds by default; `0 < timeout ≤ 86400`) throws `Pact.CompletionTimeout`, a cancelled task throws `CancellationError`, and an error thrown by the test function is rethrown. Nothing calls `XCTFail`. See MIGRATION.md, "The completion-handler run".
* Breaking: Failures are thrown, not reported with `XCTFail`. `ErrorReportable` and `FileString` are gone. `Pact.run` rethrows what the test body throws, unchanged, so `XCTSkip`, `XCTUnwrap`, `#require`, `Test.cancel()`, cancellation and `#expect(throws:)` work inside the body as they do outside it. One exception: when the mock server had received a request that no interaction expects, or that did not match, `run` throws `PactError.verificationFailed(mismatches:bodyError:)`, which carries the body's error and every mismatch, because that request usually caused the body's error. Expected requests that have not arrived yet do not count. Nothing is written in either case, where 1.x could still write the interaction. `run` therefore has untyped `throws`; every other failure is a `PactError`. See MIGRATION.md, "Errors and failures".
* Breaking: The 1.x types `Matcher.*` and `ExampleGenerator.*` are replaced by static functions on `PactValue`: `Matcher.SomethingLike` is `.like`, `EachLike` is `.eachLike`, `RegexLike` is `.regex` (the pattern comes first), `IncludesLike` is `.includes` (an array, not variadic), `OneOf` is `.oneOf`, `EachKeyLike` is `.eachKeyLike` (it takes the whole map), and the generators are `.randomInt`, `.randomUUID`, `.dateTime` and so on. Values are `PactValue`, not `Any`, and a `Float` becomes a `Double`. `Matcher` and `ExampleGenerator` are no longer types that your code names, and `PactValue` is a struct, so there is no `switch` over it. See MIGRATION.md, "Matchers and generators".
* Breaking: Generators match by type by default. 1.x generators pinned the example, so the provider had to return it. Pass `verification: .exactExample` for the 1.x behaviour; the pact then has an `equality` matcher beside the generator. Inside `eachLike`, 1.x effectively verified by type, so `.exactExample` there is stricter than 1.x. See MIGRATION.md, "Generators verify by type".
* Breaking: Date and time formats are limited to the letters and widths that the Pact core 0.5.13 reads and generates; `D`, `w`, `k`, `K`, `Y`, `e` and `c` are rejected (for `Y`, write `y`; for `e` and `c`, write the name with `E` or `EEEE`), and any other letter or width throws `PactError.invalidInteraction` naming it. A `format` key is always written, where 1.x wrote none for the default formats. 1.x's `YYYY-MM-DD` meant a week-based year and the day of the year: write `yyyy-MM-dd`. Examples in the pact file are in UTC; values generated at run time are in the local time zone. See MIGRATION.md, "Dates and times".
* Breaking: `run` checks every `.regex` matcher with the Pact core before the mock server starts, as a whole-value match. An invalid pattern, or an example that the pattern does not match as a whole, throws `PactError.invalidInteraction` naming the body, header, query parameter or path. 1.x only checked that the example contained a match, with Foundation's regular expressions, so an example 1.x accepted can now throw: make the example match the whole pattern. The pattern is compiled by Oniguruma, the engine the Pact core's mock server matches with, so a pattern that Foundation accepted and Oniguruma rejects throws too. In a header the core trims the value and, for its multi-value headers such as `Accept` and `Vary`, matches each comma-separated element on its own; the check does the same. The example of a `randomString(regex:)` generator that is verified by its pattern, and the `generate` example of an `includes` matcher combined with `.or`, are checked too. See MIGRATION.md, "New checks before a run".
* Breaking: `eachLike(_:min:max:count:)` throws `PactError.invalidInteraction` for `min` greater than `max` (1.x swapped the two bounds; pass them in order), for `min` below 0, `max` below 1 or a negative `count`, and for an example of more than 1000 elements. See MIGRATION.md, "New checks before a run".
* Breaking: Generator arguments are checked: `randomDecimal(digits:)` below 1 or above 9 (1.x capped `digits` at 9), `randomInt` with `min` greater than `max` or `min` equal to `Int32.max`, and `randomString(size:)` or `randomHexadecimal(digits:)` outside the ranges in their documentation, throw `PactError.invalidInteraction`. Stay within the range. See MIGRATION.md, "New checks before a run".
* Breaking: `includes([])`, `oneOf([])` and `eachKeyLike([:])` throw `PactError.invalidInteraction`, and so does a `oneOf` value that is not a string, a number or a boolean. 1.x did not check them. Give at least one value. See MIGRATION.md, "New checks before a run".
* Breaking: `like`, `equalTo`, `fromProviderState` and an `eachKeyLike` entry throw `PactError.invalidInteraction` for an array of two or more elements that holds matchers. 1.x wrote per-index rules, which the Pact core cannot express. Use `eachLike`, or a plain array. See MIGRATION.md, "New checks before a run".
* Breaking: An interaction needs a description, a request, a response, and a status from 100 to 599; otherwise `Pact.run` throws `PactError.invalidInteraction`. 1.x did not check them. See MIGRATION.md, "New checks before a run".
* Breaking: An empty provider state name, an empty query parameter name, an empty list of values for a query parameter (use `[.null]`), an empty header name, and a header name repeated with other letter case throw `PactError.invalidInteraction`. 1.x did not check them. Name every state, parameter and header once. See MIGRATION.md, "New checks before a run".
* Breaking: A NUL character in any text that goes to the Pact core throws `PactError.invalidInteraction` (or `invalidPact` for a name). 1.x did not check for it. Remove it. See MIGRATION.md, "New checks before a run".
* Breaking: A request path must be a string that starts with `/` (a number or boolean such as `path: 1` is not sent as text any more), or a matcher or generator whose example starts with `/`; a `fromProviderState` expression at the path that holds `${` must start with `/` or `${` (a bare parameter name is not judged). Anything else throws `PactError.invalidInteraction`. 1.x sent the path as text and did not check a path matcher's example. See MIGRATION.md, "New checks before a run".
* Breaking: A header or query value that is an array or an object (or a matcher or generator that holds one), a plain `null` or a matcher that holds `null` outside a query, and a matcher or generator on more than one value of one query parameter throw `PactError.invalidInteraction`. 1.x did not check them. Use one plain value, or a matcher, per value. See MIGRATION.md, "New checks before a run".
* Breaking: A `Content-Type` header given as a matcher or generator whose example is not a JSON type throws `PactError.invalidInteraction` when the part has a body, because such a body is always sent as JSON. Give it a JSON example (for `includes`, pass `generate:`), or give `Content-Type` as a plain value to send a non-JSON body. A plain `Content-Type` that is not a string (such as `1` or `true`) throws when the part has a body, and so does a non-JSON `Content-Type` with a body that is not a plain string. 1.x sent such a body as JSON and such a value as text without complaint. See MIGRATION.md, "New checks before a run".
* Breaking: An object key that starts with `pact:` in a body or in provider state parameters, and a matcher or generator in provider state parameters, throw `PactError.invalidInteraction`. 1.x wrote the keys as given, and its state parameters were `[String: String]`. Rename the key, and give plain parameter values. See MIGRATION.md, "New checks before a run".
* Breaking: `Pact.run` throws `PactError.invalidInteraction` when the same interaction appears twice in one `run`, and, within one process, when a different interaction reuses the description and provider state names of another one in the same pact file, or when an interaction without provider states and one with provider states share a description, in either order (normally before it starts a mock server; after the test body when the pact directory was deleted since the earlier write or two runs overlap). 1.x kept the last one silently, or replaced the stateful interaction. Give each interaction a description of its own. See MIGRATION.md, "New checks before a run".
* Breaking: `Pact.run` throws `PactError.invalidPact` for an empty consumer or provider name or one that contains `/` or NUL, for a file name longer than 255 bytes, and for a `directory` that is not an absolute file URL, that has a base URL (use `base.appending(path:)`), that names a host other than `localhost`, that has user information, a port, a query or a fragment, or that has an encoded `/` or NUL in its path. Within one process it also throws when two different consumer and provider pairs give the same pact file name in one directory (`a-b` with `c`, and `a` with `b-c`), ignoring case on every volume (a case-sensitive volume gets a false positive for names that differ only in case). 1.x wrote elsewhere, or relative to the working directory. See MIGRATION.md, "New checks before a run".
* Breaking: `Pact.run` with no interaction throws `PactError.invalidPact`. 1.x ran the last `uponReceiving`. Pass at least one interaction. See MIGRATION.md, "New checks before a run".
* Breaking: The deprecated completion-handler `run` throws `PactError.invalidPact` when `timeout` is not finite or is outside `0 < timeout ≤ 86400`. 1.x accepted any value. Pass a timeout in that range, or move to `run(_:body:)` and the test framework's time limit. See MIGRATION.md, "New checks before a run".
* Breaking: Pact files always merge, as 1.x did by default; 1.x's `merge: false` has no equivalent. Several test processes can write one pact file: `swift test` runs XCTest and Swift Testing in separate processes, and parallel testing adds more. The Pact core locks the file for each write. To start from an empty pact file, delete the pact directory before the test run, in a CI step or a scheme pre-action (README, "Pact files and parallel test runs"). A run of one test writes only that test's interactions, and a run that is killed during a write can leave an empty or unreadable file. A description reused across processes is not detected: the later write replaces the earlier one, and under `swift test --parallel` every XCTest test is its own process, so nothing detects a reuse between XCTest tests. On the iOS simulator, do not use the temporary directory, which does not survive to the next run: a directory built from `#filePath` keeps the file. The file is written on physical iOS devices too, where 1.x skipped the write, so pass a directory the app can write; and it is written before `run` returns, and not at all when `run` throws. See MIGRATION.md, "Pact files".
* Breaking: A 2.0 pact differs from a 1.x pact for the same test: `eachKeyLike` writes a `values` matcher at the map; `.exactExample` adds an `equality` matcher beside a generator; date and time generators always write `format`; `includes` with `.or` is one regular expression; a JSON body gets `Content-Type: application/json` where 1.x wrote none; `oneOf` escapes `-`; keys that are not plain identifiers are written in bracket form; a query integer is written as `42`, not `"[42]"`; and `metadata.pactSwift.version` names the 2.0 version. See MIGRATION.md, "What the pact file holds".
* Breaking: `scheme: .secure` is replaced by `transport: .https`. Send requests to `server.baseURL` (127.0.0.1) and trust the certificate with `MockServerTrustDelegate`; the completion-handler `run` gives only a `URL`, so use `run(_:body:)` with `.https`. See MIGRATION.md, "HTTPS mock servers".
* Breaking: `ProviderVerifier` is a struct, and `verify(options:)` is `async`, throws `VerificationError` and returns a `VerificationReport`. The `file:`, `line:` and `completionBlock:` parameters and the `Result<Bool, VerificationError>` return value are gone, nothing calls `XCTFail`, and the Pact core's verifier text goes to standard output. See MIGRATION.md, "Provider verification".
* Breaking: `VerificationError.error(String)` is replaced by `invalidOptions(reason:)`, `verificationFailed(VerificationReport)`, `coreFailure(code:message:)` and `cancelled`. See MIGRATION.md, "Provider verification".
* Breaking: A verification that verifies no interaction fails with `verificationFailed`: a directory with no pact for the provider, a filter that matches nothing, and a filter that is not a valid regular expression. See MIGRATION.md, "Provider verification".
* Breaking: `Provider(url:port:)` is replaced by `Provider(name:url:port:)`, and a `.directories` source needs `name`. The URL is split into scheme, host and base path; a URL with another port, a query or a fragment is rejected. See MIGRATION.md, "Provider verification".
* Breaking: `Options(logLevel:)` and `Options.LogLevel` are gone: set `PACT_LOG_LEVEL`. `Options(requestTimeout:)` is new, with a default of 5 seconds. Options are validated before the core runs: an empty provider name or tag, an empty or blank branch, and an IPv6 host, are rejected. See MIGRATION.md, "Provider verification".
* Breaking: `PactBroker.Either<SimpleAuth, APIToken>` is replaced by `PactBroker.Authentication` (the cases `.auth` and `.token` are unchanged). `PactBroker.VerificationResults(providerVersion:providerTags:)` becomes `VerificationResults(providerVersion:buildURL:)` (the provider's branch and tags are on `PactBroker`, see below), and publishing with an empty provider version throws, where 1.x skipped publishing without a message. `WIPPacts(since:providerVersion:)` is `WIPPacts(since:)`, and its date uses the calendar year, where 1.x's week-based year gave the wrong year in late December. Every broker source uses the pacts-for-verification request, and several `.states` or `.descriptions` values are one alternation. See MIGRATION.md, "Provider verification".
* Breaking: Consumer versions are selected by branch or environment, not by tag. `VersionSelector(tag:fallbackTag:latest:consumer:)` and `PactBroker(consumerTags:)` are replaced by `ConsumerVersionSelector` and `PactBroker(consumerVersionSelectors:)`, made with `.mainBranch()`, `.branch(_:)`, `.matchingBranch()`, `.deployedOrReleased()`, `.deployed(to:)` or `.released(in:)`, each with an optional `consumer:`. There is no tag selector, and `ConsumerVersionSelector` is not `Codable`. Consumers must publish their pacts with a branch, and record their deployments or releases, before a provider can target them with 2.0: with no selectors the broker still verifies a consumer that publishes only with tags (its latest pact, or the latest version tagged with the consumer's main branch name), but no selector targets a tag such as `production`, so record deployments for that. Pipelines move from `can-i-deploy --to <tag>` to `--to-environment` with recorded deployments, for the provider too. The provider's branch is `PactBroker(providerBranch:)`, and its tags are `PactBroker(providerTags:)` (deprecated, see below); both are sent when the pacts are fetched, with or without publishing; `.matchingBranch()` needs the branch, and `includeWIP:` needs the branch or tags. `includePending:` is a `Bool` that defaults to `false`. See MIGRATION.md, "Consumer version selectors".
* Breaking: The pacts sources `.directories` and `.files` take absolute file URLs (`[URL]`) instead of paths (`[String]`). A relative path was read from the working directory, which differs between `swift test`, Xcode and the simulator. A URL that is not a file URL, is relative to a base URL, has a host other than `localhost`, has user information or a port, has a query or fragment, has an encoded `/` or NUL in its path, or has a relative path throws `invalidOptions`. See MIGRATION.md, "Pact sources".
* Breaking: Public enums that may gain cases in a 2.x release are `@nonexhaustive` (SE-0487): `PactError`, `Mismatch.Kind`, `Transport`, `HTTPMethod`, `UUIDFormat` and `GeneratorVerification`, and, in `PactSwiftVerifier`, `ProviderVerifier.VerificationError`, `ProviderVerifier.Options.PactsSource`, `ProviderVerifier.Options.FilterPacts` and `PactBroker.Authentication`. In 1.x, a `switch` over the enums that they replace (`TransferProtocol`, `PactHTTPMethod`, `ExampleGenerator.RandomUUID.Format` and `PactBroker.Either`) compiled without `@unknown default:`; `PactError`, `Mismatch.Kind` and `GeneratorVerification` are new. A `switch` over one of them in another package needs `@unknown default:` (an error in the Swift 6 language mode, a warning in Swift 5). Adding a case to them is not a breaking change in 2.x. `PactValue.Combine` (`and`, `or`) is closed. See MIGRATION.md, "Public enums that may gain cases".
* Breaking: Removed without replacement: the Objective-C API (`PFMockService`, the `Objc*` matcher and generator classes and enums (including `ObjcUUIDFormat` and the misspelt `OjbcDateTimeExpression`), `ObjCProviderState`, `objCGiven`, `objCWithRequest`, `objCWillRespondWith` and `@objc` on `Interaction`, `PactHTTPMethod` and `TransferProtocol`); Linux, tvOS and Carthage; the API that was tied to XCTest (`file:` and `line:`, `ErrorReportable`, `FileString`, `XCTFail` reporting, `run`'s `timeout:` except in the deprecated form, and the start retry); `PACT_OUTPUT_DIR` and the default directories; and `MockService.uponReceiving` and `verify:`. See MIGRATION.md, "Removed without replacement".
* Deprecated: the `PactBroker` initialiser that takes `providerTags:` is kept for the 2.x releases and will be removed in 3.0, because branches and environments have replaced tags in the Pact Broker. Pass `providerBranch:` instead, record deployments with `record-deployment`, and check with `can-i-deploy --to-environment`. Calling it warns. See MIGRATION.md, "Consumer version selectors".
* Deprecated: the completion-handler `Pact.run(_:timeout:testFunction:)` (the 1.x `run { baseURL, done in }` body, async, with `baseURL` as a `URL`) is kept for the 2.x releases and will be removed in 3.0. It throws `Pact.CompletionTimeout` (with `seconds`) when `done` is not called in time, and `CancellationError` when the task is cancelled while it waits. `Pact.CompletionTimeout` is public, so a timeout is matched by type, not by its text.
* An `https` mock server can be trusted by a `URLSession`: call `MockServer.trustCredential(for:)` from your delegate, or use `MockServerTrustDelegate`. Both accept the server only for `127.0.0.1` and its port. The Pact core makes a new self-signed certificate for each server, and no certificate authority signs it.
* The Pact core's log goes to standard error, at the level of `PACT_LOG_LEVEL` (`trace`, `debug`, `info`, `warn`, `error` by default, or `off`). `PACT_ENABLE_LOGGING=all` still means `debug`.
# 1.1.0 - v1.1.0
* 8a30412 - Merge pull request #97 from huwr/huwr/sendable-done-function (Marko Justinek)
* 34c8056 - Make the `done` function Sendable (Huw Rowlands)
# 1.0.2 - v1.0.2
* d511cc4 - chore: Bumps dependency version number (Marko Justinek)
# 1.0.1 - v1.0.1
* c3aed20 - chore: Bumps mock server version to v0.4.2 (Marko Justinek)
* 2404e83 - fix: Resolves SomethingLike matcher ignoring nested matchers (#93) (#94) (Marko Justinek)
* b024615 - Chore: Update README (Marko Justinek)
# 1.0.0 - v1.0.0
* d8d2e51 - docs: Update build status badge in README (Marko Justinek)
* 12d25bd - chore: Bump mock server version (Marko Justinek)
* 9950c02 - ci: Refactor CI workflow for Linux (Marko Justinek)
* a1713ae - fix: Resolve unsupported import for Linux (Marko Justinek)
* 2b28836 - tech: Updates to CI workflows (Marko Justinek)
* c8f7e40 - tech: Update gitignore (Marko Justinek)
* 2ed2c48 - tech: Removes toolbox package dependency (Marko Justinek)
* a7195b4 - chore: Bumping up minimum macOSX deployment target (Marko Justinek)
* dc616b9 - chore: Setting exact version for mock server dependency (Marko Justinek)
* a56db23 - docs: Updates EachLike example in-code docs (Marko Justinek)
# 0.13.1 - v0.13.1
* a4ce230 - tech: Re-introduces CI workflow on macOS 10.15 (surpher)
* a376128 - fix: Adds compiler check for _implementationOnly imports (surpher)
* 89af3d7 - bugfix: Fixes Obj-C interface for merge feature (surpher)
* d4376cf - tech: Sets minimum version for dependency (surpher)
* f3703ed - chore: Fix dependency version (surpher)
* 795f409 - fix: Attempt to fix unit tests on CI (surpher)
* 977ecb4 - chore: Removing another print statement in unit test (surpher)
* 2cb7187 - fix: Tests with merge flag (surpher)
* c5d3d54 - fix: Disable logging in Xcode scheme (surpher)
* 8d415a9 - test: Increase timeout for test making multiple requests (surpher)
* 27fe3b7 - fix: Remove print statement from unit test (surpher)
* 0181b46 - chore: Adds project-level copyright template (surpher)
# 0.13.0 - v0.13.0
* 2bbb90f - chore: Clean up in-code documentation (surpher)
* 80667bd - fix: Fixes type-os in inline documentation (Marko Justinek)
* 4856bd1 - refactor: Using typealias for code readability (Marko Justinek)
* ceb08db - docs: Update inline documentation for eachKeyLike (Marko Justinek)
* aac0236 - refactor: Makes eachKeyLike matcher API similar to existing matchers (Marko Justinek)
* 9565d9c - fix: Invalid processing of eachKeyLike matcher (Marko Justinek)
* 4d98eb5 - refactor: Making internal parameter a non-mutating property (Marko Justinek)
* 197e5b0 - feature: Adds EachKeyLike matcher (Marko Justinek)
# 0.12.1 - v0.12.1
* f992c7c - tech: Updates to unit tests script (Marko Justinek)
* 28a3d76 - chore: Lock in mock service dependency version (Marko Justinek)
* 0501132 - feat: Init MockService with merge contract file Bool flag (Marko Justinek)
* eeffc8b - feat: Don’t finalize Pact contract when running on physical devices (Marko Justinek)
* a0c7ae6 - fix: Add homebrew bin folder to PATH (Marko Justinek)
* f90c382 - docs: Update README (Marko Justinek)
* a04d0dc - docs: Update README for Carthage setup (Marko Justinek)
* 9e778d9 - fix: Keep the reference alive (Marko Justinek)
* 9daecd4 - docs: Dropping support for Carthage (Marko Justinek)
* 88bf3f5 - chore: Remove print statement (Marko Justinek)
* c150786 - tech: Dropping CI workflow for macOS 10 and Xcode 12.x (Marko Justinek)
* 85e76b7 - chore: Ignoring Package.resolved (Marko Justinek)
* 0e7b7b1 - fix: Explicitly referencing self in closures for Swift 6 (Marko Justinek)
* 1c58927 - chore: Remove print statement (Marko Justinek)
* e33b0e8 - docs: Update README re Carthage version (Marko Justinek)
* 823e377 - fix: Import PactSwiftMockServer as implementation only (Marko Justinek)
* 6c9c3a1 - Update README.md (Marko Justinek)
* 959d987 - Update README.md (Marko Justinek)
* 4709275 - docs: Update README (Marko Justinek)
* e0c4d04 - chore: Update README (Marko Justinek)
# 0.12.0 - v0.12.0
* 6611b13 - feat: Add support for datetime expressions (#84) (Marko Justinek)
* 02807e6 - fix: CI build environment for legacy platform (Marko Justinek)
* ba34db8 - tech: Remove pact_ffi commit pinning due cargo version (Marko Justinek)
* 2e745b2 - tech: Configures GitHub actions to use Xcode 13.2 (Marko Justinek)
* 33612da - docs: Update example in inline documentation (Marko Justinek)
# 0.11.2 - v0.11.2
* 0d6d9b9 - test: Add basic tests for random UUID (Marko Justinek)
* 0b10fbf - docs: Wrap inline documentation comments (Marko Justinek)
* f41a291 - fix: Sets randomUUID value with format (Marko Justinek)
# 0.11.1 - v0.11.1
* b134e29 - feat: Enhance random UUID example generator (Marko Justinek)
* 812cc4e - fix: Silencing SwiftLint error (Marko Justinek)
* a22a0e0 - doco: Update EachLike matcher code comments (Marko Justinek)
* 520ffd6 - chore: Update README.md (Marko Justinek)
* 8c816a1 - test: Add tests for ObjC FromProviderState matcher (Marko Justinek)
* 0d3f2a8 - test: Improves test coverage of AnyEncodables (Marko Justinek)
* 74207a7 - refactor: Change capure list in completion block (Marko Justinek)
* fabcc6d - chore: Code documentation cleanup (Marko Justinek)
* ff78112 - tech: Pin pact_ffi build for Linux to a specific commit sha (Marko Justinek)
* 47b9a64 - refactor: Checks for errors before setup and verify (Marko Justinek)
* a86ebc2 - feat: Bail mock server setup and verification early (Marko Justinek)
* b5b6120 - fix: RegexLike matcher validates value against pattern (Marko Justinek)
* 207812b - doco: Add high level explanations (Marko Justinek)
* 768883b - doco: Update CONTRIBUTING with link to Conventional Commits (Marko Justinek)
* 3c7c84c - tech: Adds a GitHub workflow for PRs (Marko Justinek)
* 368a51b - tech: Require titles and commit messages to follow semantic messages (Marko Justinek)
# 0.11.0 - v0.11.0
* ee6c1ca - fix: Failing unit tests (Marko Justinek)
* 93286f5 - doco: Update readme for v0.11.0 (Marko Justinek)
* ad6a51e - feature: Verify a set of interactions in Obj-C project (Marko Justinek)
* 71e9a3c - refactor: Renames validate argument to verify (Marko Justinek)
* f670aa4 - feature: Validate multiple interactions (Marko Justinek)
* b9f16e0 - doco: Re-arrange README content (Marko Justinek)
# 0.10.0 - v0.10.0
* 9b0231a - doco: Update README.md (Marko Justinek)
* a353ff1 - chore: Update dependency version (Marko Justinek)
* 78445ac - refactor: Rename argument in MockService initialser (Marko Justinek)
* c12e57e - fix: Failing tests on Linux (Marko Justinek)
* 44e054b - refactor: Upgrade PactSwiftMockServer version (Marko Justinek)
* 8ec91fc - feat: Instantiate MockService with Pact directory path (Marko Justinek)
* efd1d7f - chore: Update README.md (Marko Justinek)
* 7f69099 - tech: Exit release script when no version args provided (Marko Justinek)
# 0.9.0 - v0.9.0
* d8514f9 - chore: Use depenecy version that supports provider verification (Marko Justinek)
* d9c3c62 - doco: Update README.md (Marko Justinek)
* e989267 - refactor: Update APIToken type initializer (Marko Justinek)
* b6addd6 - fix: Error message and copyrights (Marko Justinek)
* a640a09 - test: Add unit tests for provider verification interface (Marko Justinek)
* 124fc42 - doco: Update documentation for Provider Verification (Marko Justinek)
* c2b409e - refactor: Provider verification options (Marko Justinek)
* 6c3ab0a - refactor: Reduce namespacing for provider verification (Marko Justinek)
* 176d7eb - feature: Provider verification (Marko Justinek)
* 2de9622 - feat: Type safe ProviderVerifier options (Marko Justinek)
* 31edb21 - feature: Provider verification MVP (Marko Justinek)
* 4e55bda - doco: Improve example test in README.md (Marko Justinek)
* f2b6bec - tech: Run after_success CI step on ubuntu (Marko Justinek)
# 0.8.2 - v0.8.2
* bfbbd78 - fix: Makes OneOf matchers init public (Marko Justinek)
* 98cefb7 - doco: Update examples in README.md (Marko Justinek)
# 0.8.1 - v0.8.1
* e353841 - chore: Update PactSwiftMockServer dependency version (Marko Justinek)
* f023414 - doco: Update README and project structure ADR (Marko Justinek)
# 0.8.0 - v0.8.0
* 934f7d1 - feat: Matching against Provider State injected value (Marko Justinek)
# 0.7.1 - v0.7.1
* b663cdd - fix: Update Obj-C interface for PFMockService.run (Marko Justinek)
# 0.7.0 - v0.7.0
* 18cee4f - fix: Each test runs on own mock server (Marko Justinek)
* f31b2f4 - feat: Hides baseURL property to return it in .run() function (Marko Justinek)
* 817b0b0 - ci: Remove pull request trigger (Marko Justinek)
* fa39340 - ci: Add config file for Semantic PR checks (Marko Justinek)
* 7b3fc1d - tech: Specifies on what branches to run CI (Marko Justinek)
# 0.6.2 - v0.6.2
* 9796047 - fix: Dependency versions (Marko Justinek)
* 2276fb6 - tech: Ignoring a test on Linux (Marko Justinek)
* b77aa80 - fix: Bugfixes (Marko Justinek)
* 9f59e3a - fix: Drop Linux testing on CI (Marko Justinek)
# 0.6.1 - v0.6.1
* a3f74ed - feat: Linux support (Marko Justinek)
* 6b63f31 - fix: Package.swift indentation (Marko Justinek)
* ad4ec02 - tech: Fix release script (again) (Marko Justinek)
* c5be211 - chore: Refactor DSL processing (Marko Justinek)
* 026d45c - chore: Improve code documentation (Marko Justinek)
* 34e5c41 - chore: Project files cleanup (Marko Justinek)
* f34f22d - chore: Remove Package.resolved from repo (Marko Justinek)
* 05742c0 - chore: Improve Matchers documentation in code (Marko Justinek)
* dcc23ed - chore: Commit Package.resolved to latest dependencies (Marko Justinek)
* 482f02f - tech: Improve test script (Marko Justinek)
* a0503f0 - chore: Update CONTRIBUTING.md (Marko Justinek)
* 46cbb17 - chore: Improve the release script (Marko Justinek)
# 0.5.0 - Release v0.5.0\n
* 3d0c4cc - chore: Release prep (Marko Justinek, Mon Jul 5 21:40:20 2021 +1000)
* bca1caf - fix: CI build workflows for swift package (Marko Justinek, Mon Jul 5 17:54:40 2021 +1000)
* 3edb4b2 - fix: Failing test in SPM (Marko Justinek, Mon Jul 5 17:43:24 2021 +1000)
* 215b5af - feat: Rename the waitFor paramter into timeout (Marko Justinek, Mon Jul 5 17:37:37 2021 +1000)
* 725d6c8 - chore: Skip a test if testing a swift package (Marko Justinek, Mon Jul 5 17:33:37 2021 +1000)
* 75ad882 - chore: Remove implementationOnly import for PactSwiftMockServer (Marko Justinek, Mon Jul 5 17:26:20 2021 +1000)
* 54aed81 - chore: Add Xcode version to Build workflows (Marko Justinek, Mon Jul 5 17:24:30 2021 +1000)
* 9d14dc0 - chore: Update metadata version (Marko Justinek, Mon Jul 5 17:22:25 2021 +1000)
* b0461e6 - chore: Update CI pipeline configuration (Marko Justinek, Mon Jul 5 16:23:52 2021 +1000)
* 5a59712 - chore: Remove unused resolved package (Marko Justinek, Mon Jul 5 16:23:40 2021 +1000)
* 258f606 - chore: Remove XCFramework in favour of sharing source (Marko Justinek, Mon Jul 5 16:23:20 2021 +1000)
* 9f0480d - chore: Expose as non-binary SPM package (Marko Justinek, Mon Jul 5 16:22:40 2021 +1000)
* 1bd93d5 - chore: Remove dead code (Marko Justinek, Mon Jul 5 16:21:33 2021 +1000)
* d22cf40 - chore: Slight improvements to release script (Marko Justinek, Mon Jun 14 16:00:27 2021 +1000)
* 6a266cc - fix: Update reference to source file in release script (Marko Justinek, Sun Jun 13 18:55:06 2021 +1000)
* 27f3956 - chore: Update script name (Marko Justinek, Sun Jun 13 18:54:48 2021 +1000)
* 30954ca - chore: Remove spec2 files (Marko Justinek, Sun Jun 13 17:04:25 2021 +1000)
