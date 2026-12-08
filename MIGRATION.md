# Moving from PactSwift 1.x to 2.0

PactSwift 2.0 is a rewrite. It keeps what a Pact test does, and changes how you write it: the mock service is a `Pact` value, interactions are values, matchers and generators are functions on `PactValue`, and every failure is thrown instead of reported with `XCTFail`. This guide lists every change that you have to act on. The [README](README.md) describes 2.0 itself.

## Steps

1. Raise the toolchain and the deployment targets: Xcode 27.2 or later, iOS 17 and macOS 14, arm64 only (see "Requirements").
2. Replace the package: remove the 1.x dependency and depend on `https://github.com/nmcc24/PactSwift` (see "Installation and products").
3. Replace `MockService` with `Pact` (see "From MockService to Pact").
4. Rewrite the interactions and their values: `Interaction`, `PactValue` and the matcher and generator functions (see "Interactions" and "Matchers and generators").
5. Replace `mockService.run { baseURL, done in }` with `try await pact.run(interaction) { server in }`, or keep the deprecated form for now (see "Running a test" and "The completion-handler run").
6. Delete the pact directory before each test run (see "Pact files").
7. Run the tests and fix each `invalidInteraction` with the table in "New checks before a run".
8. Compare the new pact files with the old ones. "What the pact file holds" lists what changes.

## Requirements

- Xcode 27.2 or later, and Swift 6.4 tools. 1.x used `swift-tools-version:5.3` and Swift 5 mode.
- Deployment targets iOS 17 and macOS 14. 1.x supported iOS 12, macOS 10.13 and tvOS 12. A package that depends on PactSwift must declare at least these platforms.
- arm64 only. Intel Macs and x86_64 simulators are not supported; build for the simulator with `ARCHS=arm64`. The [README](README.md#requirements) has the details.
- Linux and tvOS are not supported. 1.x built on Linux with a separate `libpact_ffi.so`.

## Installation and products

- PactSwift is a Swift package, and SwiftPM is the only way to get it. The Xcode project, Carthage (`Scripts/carthage`) and the XCFramework distribution are gone.
- The package URL is `https://github.com/nmcc24/PactSwift`. SwiftPM names a package by the last part of its URL, so it clashes with upstream's 1.x: remove the 1.x dependency first (see [Package identity](README.md#package-identity)).
- 1.x depended on `PactSwiftServer` (the `PactSwiftMockServer` product). 2.0 depends on no package. It downloads its Pact core, version 0.5.14, as a binary target from a release of this repository.
- Provider verification is the separate product `PactSwiftVerifier`, with `import PactSwiftVerifier`. In 1.x it was part of `PactSwift`. Add the product to the test targets that verify a provider, and only to those.

## From MockService to Pact

| 1.x | 2.0 |
|---|---|
| `MockService(consumer:provider:scheme:writePactTo:merge:)` | `Pact(consumer:provider:directory:transport:)` |
| `writePactTo:` (optional) | `directory:` (required, an absolute file URL) |
| the `PACT_OUTPUT_DIR` variable, then `~/Documents` on macOS (a sandboxed app always used its container's Documents folder), or `/tmp/pacts` on iOS and tvOS | none: the directory is always the one you pass |
| `merge: true` (the default) | always merged |
| `merge: false` | no equivalent: delete the pact directory before the run |
| `scheme: .standard` and `.secure` (`TransferProtocol`) | `transport: .http` and `.https` (`Pact.Transport`) |
| `static var mockService`, shared by the tests of a class, collecting interactions with `uponReceiving` | a `Pact` value per test or per suite; the interactions go to `run` |

`PACT_OUTPUT_DIR` is not read any more, and the defaults are gone, so the location of the pact file is always the one the test names. Each `run` writes its interactions. Runs with the same consumer, provider and directory merge into one file.

<!-- not compiled: 1.x -->
```swift
static var mockService = MockService(consumer: "Example-iOS-app", provider: "some-api-service")
```

In 2.0:

<!-- compiled: migration-pact -->
```swift
let pact = Pact(
  consumer: "Example-iOS-app",
  provider: "some-api-service",
  directory: pactDirectory,
  transport: .http
)
```

## Interactions

- `mockService.uponReceiving("…")` becomes `Interaction("…")`, a value. Each builder returns a changed copy, and nothing keeps track of it. 1.x code often discarded the result of `mockService.uponReceiving(…).given(…).withRequest(…).willRespondWith(…)`, because `MockService` remembered the current interaction. In 2.0, store the result and pass it to `run`. A discarded builder result is an unused-result warning, which is an error when you build with warnings as errors.
- `given("…")` compiles as before. It now takes optional parameters: `given(_ state: String, _ params: [String: PactValue] = [:])`. `given(Interaction.ProviderState...)` and `given([Interaction.ProviderState])` stay.
- `ProviderState(description:params: [String: String])` becomes `Interaction.ProviderState(_ name:params: [String: PactValue])`. The parameters are plain values: a matcher or a generator throws.
- `PactHTTPMethod` (`.GET`) becomes `Interaction.Method` (`.get`). The raw value is the upper-case method. It is nested, so it cannot clash with another module's `HTTPMethod`, such as Alamofire's.
- `withRequest(method:path: PactPathParameter, query: [String: [Any]]?, headers: [String: Any]?, body: Any?)` becomes `withRequest(method:path: PactValue, query: [String: [PactValue]] = [:], headers: [String: PactValue] = [:], body: PactValue? = nil)`. `headers: nil` is left out. `willRespondWith(status:headers:body:)` changes the same way. `PactPathParameter` is gone: a path is a `PactValue`, either a string or a matcher; a generator function throws (see "New checks before a run").

<!-- not compiled: 1.x -->
```swift
PassingTestsExample.mockService
  .uponReceiving("A request for a list of users")
  .given(ProviderState(description: "users exist", params: ["first_name": "John", "last_name": "Tester"]))
  .withRequest(
    method: .GET,
    path: "/api/users"
  )
  .willRespondWith(
    status: 200,
    headers: nil,
    body: [
      "page": Matcher.SomethingLike(1),
      "per_page": Matcher.SomethingLike(20),
      "total": ExampleGenerator.RandomInt(min: 20, max: 500),
      "total_pages": Matcher.SomethingLike(3),
      "data": Matcher.EachLike(
        [
          "id": ExampleGenerator.RandomUUID(),
          "first_name": Matcher.SomethingLike("John"),
          "last_name": Matcher.SomethingLike("Tester"),
          "renumeration": Matcher.DecimalLike(125_000.00)
        ]
      )
    ]
  )
```

In 2.0:

<!-- compiled: migration-interaction -->
```swift
let getUsers = Interaction("A request for a list of users")
  .given("users exist", ["first_name": "John", "last_name": "Tester"])
  .withRequest(method: .get, path: "/api/users")
  .willRespondWith(
    status: 200,
    body: [
      "page": .like(1),
      "per_page": .like(20),
      "total": .randomInt(min: 20, max: 500),
      "total_pages": .like(3),
      "data": .eachLike([
        "id": .randomUUID(),
        "first_name": .like("John"),
        "last_name": .like("Tester"),
        "renumeration": .decimalLike(125_000.00),
      ]),
    ]
  )
```

## Running a test

- Both 1.x forms, `run(_ file:line:verify:timeout:testFunction:)` with a `done` callback and the async `run(…testFunction: (String) async throws -> Void)`, become `try await pact.run(_ interactions..., body:)` or `run(_ interactions: [Interaction], body:)`. The body receives a `MockServer` (`baseURL: URL`, `port: UInt16`, `transport`) instead of a `String`. `run` returns what the body returns.
- `verify:` is gone: pass the interactions to `run`. `file:` and `line:` are gone, because failures are thrown at the call. `timeout:` is gone: use `.timeLimit` (Swift Testing), or `executionTimeAllowance` (XCTest) with test timeouts enabled, or cancel the task. 1.x's `timeout:` (10 seconds) failed the test by itself; in 2.0 under `swift test` with XCTest nothing does, because `swift test` never enforces `executionTimeAllowance`. A cancelled body throws `CancellationError`, and nothing is written.
- The body runs in the caller's isolation. A `@MainActor` test can touch main-actor state in it, and there is no `isolation:` parameter. A body that you pass as an argument needs the label `body:`.
- There is no start retry. A start failure throws `serverStartFailed` once.

<!-- not compiled: 1.x -->
```swift
PassingTestsExample.mockService.run(timeout: 1) { mockServiceURL, done in
  apiClient.baseUrl = mockServiceURL
  apiClient.getUsers() { users in
    XCTAssertEqual(users.count, 20)
    done()
  }
}
```

In 2.0, the test is `async throws` and needs neither `done` nor a timeout. The client here is any type that fetches the users from a base URL:

<!-- compiled: migration-run -->
```swift
let getUsers = Interaction("A request for the users of the first page")
  .given("users exist", ["first_name": "John", "last_name": "Tester"])
  .withRequest(method: .get, path: "/api/users")
  .willRespondWith(
    status: 200,
    body: [
      "page": .like(1),
      "data": .eachLike([
        "first_name": .like("John"),
        "last_name": .like("Tester"),
      ]),
    ]
  )

@Test func getsTheUsers() async throws {
  let pact = Pact(consumer: "Example-iOS-app", provider: "some-api-service", directory: pactDirectory)

  let users = try await pact.run(getUsers) { server in
    try await UsersClient(baseURL: server.baseURL).getUsers()
  }
  #expect(users.first?.firstName == "John")
  #expect(users.first?.lastName == "Tester")
}
```

## The completion-handler run

`run(_:timeout:testFunction:)` with the 1.x body `{ baseURL, done in }` is deprecated. It stays in every 2.x release and is removed in 3.0. It differs from 1.x in these ways:

- It is `async`, so the test is `async throws`.
- `baseURL` is a `URL`, not a `String`.
- When `done()` is not called within `timeout` (10 seconds by default, and `0 < timeout ≤ 86400`), `run` throws `Pact.CompletionTimeout`, whose `seconds` is the timeout.
- A cancelled test throws `CancellationError`.
- An error thrown by the test function is rethrown, and nothing calls `XCTFail`.
- Calling `done()` twice has no effect.
- Mark the test `@MainActor` if the body uses main-actor state.
- Calling it is a deprecation warning, which is an error when you build with warnings as errors. Mark the test `@available(*, deprecated)` to keep the call while you migrate.

<!-- compiled: migration-completion -->
```swift
func testGetUsersWithACompletionHandler() async throws {
  let pact = Pact(consumer: "Example-iOS-app", provider: "some-api-service", directory: pactDirectory)

  try await pact.run(getUsers, timeout: 5) { baseURL, done in
    let session = URLSession(configuration: .ephemeral)
    session.dataTask(with: baseURL.appending(path: "api/users")) { _, response, error in
      XCTAssertNil(error)
      XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
      done()
    }.resume()
    session.finishTasksAndInvalidate()
  }
}
```

## Errors and failures

- 1.x reported failures with `XCTFail`, through `ErrorReportable`. `ErrorReportable` and `FileString` are gone. 2.0 throws: a `PactError` for the pact, the body's own error unchanged, and `verificationFailed(VerificationFailure)`, with `mismatches` and `bodyError`, when the mock server saw a wrong request. After a wrong request, an `XCTSkip` or a `Test.cancel()` in the body is reported as that failure, because the wrong request is usually the cause. `run` has untyped `throws`.
- Assert on the fields of `PactError.Mismatch` (`kind`, `method`, `path` and `details`), not on message text.
- Every payload is a struct that can gain properties in 2.x: `PactError.InvalidPact` (`reason`), `InvalidInteraction` (`interactionDescription`, `reason`), `StartFailure` (`code`, `message`, `coreReason`), `VerificationFailure` (`mismatches`, `bodyError`), `WriteFailure` (`path`, `code`, `message`) and `CoreFailure` (`message`), and in `PactSwiftVerifier` `VerificationError.InvalidOptions` (`reason`) and `CoreFailure` (`code`, `message`). Write `catch PactError.serverStartFailed(let failure)` and read `failure.code`. `PactError.Mismatch.Kind.unknown(String)`, the `PactsSource` cases and the `FilterPacts` cases keep their plain values.
- A failing or throwing run writes nothing. 1.x could still write the interaction.

## Matchers and generators

The 1.x types `Matcher.*` and `ExampleGenerator.*` become static functions on `PactValue`. They are no longer types that your code names.

| 1.x | 2.0 | Note |
|---|---|---|
| `Matcher.SomethingLike(x)` | `.like(x)` | An array of two or more elements that holds matchers throws. |
| `Matcher.EachLike(x, min:max:count:)` | `.eachLike(x, min:max:count:)` | `min` above `max` throws (1.x swapped them). More than 1000 example elements throw. |
| `Matcher.IntegerLike(Int)` | `.integerLike(Int)` | |
| `Matcher.DecimalLike(Decimal)` | `.decimalLike(Decimal)`, `(Int)` or `(Double)` | The example always has a fractional part. |
| `Matcher.EqualTo(x)` | `.equalTo(x)` | As `like` for arrays that hold matchers. |
| `Matcher.MatchNull()` | `.matchNull()` | |
| `Matcher.RegexLike(value:pattern:)` and `(_:term:)` | `.regex(pattern, example:)` | The pattern comes first now. |
| `Matcher.IncludesLike(_ values: String..., combine: .AND, generate:)` | `.includes([String], combine: .and, generate:)` | An array, not variadic. `.or` becomes one regular expression. |
| `Matcher.OneOf(values: [AnyHashable])` | `.oneOf([PactValue])` | The regular expression escapes special characters (`100\.15`, `mid\-day`). |
| `["key": Matcher.EachKeyLike(x)]` | `.eachKeyLike(["key": x])` | The argument is the whole map. An empty map throws. |
| `Matcher.FromProviderState(parameter:value:)` | `.fromProviderState(expression, example:)` | `value:` was a `Matcher.FromProviderState.ParameterType` (`.bool`, `.double`, `.float`, `.int`, `.string` or `.decimal`). The example is any `PactValue`. |
| `ExampleGenerator.RandomBool()` | `.randomBool()` | |
| `ExampleGenerator.RandomDate(format:)`, `RandomTime`, `RandomDateTime` | `.randomDate(format:)`, `.randomTime(format:)`, `.randomDateTime(format:)` | See "Dates and times". |
| `ExampleGenerator.RandomDecimal(digits:)` | `.randomDecimal(digits:)` | More than 9 digits throw (1.x capped them at 9). |
| `ExampleGenerator.RandomHexadecimal(digits: UInt8)` | `.randomHexadecimal(digits: Int)` | 1 to 65535. |
| `ExampleGenerator.RandomInt(min: Int, max: Int)` | `.randomInt(min: Int32, max: Int32)` | The core's range. |
| `ExampleGenerator.RandomString(size:)` and `(regex:)` | `.randomString(size:)` and `.randomString(regex:example:)` | Size 0 to 65535. The regex form takes the example the pact file holds. |
| `ExampleGenerator.RandomUUID(format: .uppercaseHyphenated)` | `.randomUUID(format: .uppercaseHyphenated)` | `ExampleGenerator.RandomUUID.Format` is now `PactValue.UUIDFormat`. |
| `ExampleGenerator.DateTime(format:use:)` | `.dateTime(format:example:)` | |
| `ExampleGenerator.DateTimeExpression(expression:format:)` | `.dateTimeExpression(_:format:)` | |

Values are `PactValue`, not `Any`: literals, `.string(_:)`, `.int(_:)`, `.double(_:)`, `.decimal(_:)`, `.bool(_:)`, `.null`, `.array(_:)` and `.object(_:)`. A `Float` becomes a `Double`. `PactValue` is a struct, so you cannot `switch` over it. The response body of the 1.x example above, in 2.0:

<!-- compiled: migration-values -->
```swift
let body: PactValue = [
  "page": .like(1),
  "per_page": .like(20),
  "total": .randomInt(min: 20, max: 500),
  "total_pages": .like(3),
  "data": .eachLike([
    "id": .randomUUID(),
    "first_name": .like("John"),
    "last_name": .like("Tester"),
    "renumeration": .decimalLike(125_000.00),
  ]),
]
```

The example that a generator function writes into the pact file is fixed, so the file changes only when the contract does and a Pact Broker records a new pact version only then (see the table in the [README](README.md#matchers-and-generators)). The Pact core still generates a fresh value at run time. 1.x wrote random examples, so the first 2.0 run changes every generated example once. A generator function at the request path, also inside a matcher, throws: use `.regex(_:example:)` for a path your client builds, or `.fromProviderState(_:example:)` when the provider supplies the value.

## Generators verify by type

1.x generators pinned the example: the provider had to return it. 2.0 generators match by type by default, so the provider may return any value of that type. Pass `verification: .exactExample` for 1.x's behaviour. The pact then has an `equality` matcher beside the generator.

Inside `eachLike`, 1.x effectively verified a generated value by type, so `.exactExample` there is stricter than 1.x was.

## Dates and times

- The format letters and widths are limited to what the Pact core 0.5.14 reads and generates. `D`, `w`, `k`, `K`, `Y`, `e` and `c` are rejected (for `Y`, write `y`; for `e` and `c`, write the name with `E` or `EEEE`). `randomDate` takes date letters only, and `randomTime` takes time letters and offsets. The documentation comments of the three functions list them.
- A `format` key is always written. 1.x wrote none for the defaults, which are `yyyy-MM-dd`, `HH:mm:ssXXX` and `yyyy-MM-dd'T'HH:mm:ssXXX`.
- 1.x's `YYYY-MM-DD` meant a week-based year and the day of the year. Write `yyyy-MM-dd`; 2.0 rejects `Y`.
- The examples in the pact file are in UTC, and the values generated at run time are local. The [README](README.md#dates-and-times) explains both, and says which offsets work (-12:00 to +14:00 with PactSwift's core).

## New checks before a run

2.0 checks an interaction before it starts the mock server, and `run` throws `PactError.invalidPact` or `invalidInteraction` naming the problem. 1.x added none of these checks in PactSwift (the exceptions are in the table), so a test that passed before can throw now. The date-format checks are under "Dates and times".

| Check | What throws | What 1.x did | The fix |
|---|---|---|---|
| Regex examples | A `.regex` whose example the pattern does not match as a whole, or a pattern that the core rejects. The same for the example of `randomString(regex:example:)` and of `includes(.or)`, with or without `generate:`. In a header, the value is trimmed, and multi-value headers are checked per element. | It checked that the example contained a match, with Foundation, and `RandomString(regex:)` crashed when it could not generate a string. | Make the example match the whole pattern. |
| `includes` examples | `includes(.and)` whose example (`generate:`, or in a list header such as `Accept` each comma-separated element) does not contain every value, compared byte for byte as the Pact core does. | No check. | Make the example contain every value. |
| `eachLike` bounds | `min` above `max`, `min` below 0, `max` below 1, a negative `count`, or an example of more than 1000 elements. | It swapped `min` and `max`. No other check. | Pass the bounds in order, not negative, with `max` at least 1. |
| Generator ranges | `randomDecimal(digits:)` below 1 or above 9. `randomInt` with `min` above `max`, or `min` equal to `Int32.max`. `randomString(size:)` and `randomHexadecimal(digits:)` outside their ranges. | It capped `digits` at 9. `randomDecimal` with fewer than 1 digit, `randomInt` with `min` above `max` and a negative string size crashed. | Stay within the ranges in "Matchers and generators". |
| Empty lists and maps | `includes([])`, `oneOf([])` and `eachKeyLike([:])`. A `oneOf` value that is not a string, a number or a boolean. | No check. | Give at least one value. |
| Arrays holding matchers | `like`, `equalTo`, `fromProviderState`, or an `eachKeyLike` entry, holding an array of two or more elements with matchers. | It wrote per-index rules, which the Pact core cannot express. | Use `eachLike`, or a plain array. |
| Interaction shape | An empty description, no request, no response, or a status outside 100 to 599. | No check. | Complete the interaction. |
| Empty or repeated names | An empty provider state name. An empty query parameter name, or an empty list of values for one (use `[.null]`). An empty header name, or a header name repeated with other letter case. | No check. | Name every state, parameter and header once. |
| NUL | A NUL character in any text that goes to the core. | No check. | Remove it. |
| Path | A plain path that is not a string starting with `/`, or a matcher whose example does not. A generator function (`randomInt` … `dateTimeExpression`), also inside a matcher. A `fromProviderState` expression with `${` must start with `/` or `${`. A space, a control character or non-ASCII text in a plain path or a matcher example at the path (write it percent-encoded). A `?` or `#` in a plain path, in the example of a matcher at the path, or in a `fromProviderState` expression with `${`. | The path was sent as text, unchecked. A generator at the path matched by equality on its example, while the provider was sent a newly generated path, so the interaction could not pass both sides. | Start the path with `/`. Use `.regex(_:example:)` or `.fromProviderState(_:example:)` instead of a generator. Give query parameters as `query:`, and percent-encode the rest (`/a%20b`). |
| Header names and values | A request or response header name that is not an RFC 9110 token: only letters, digits and ``!#$%&'*+-.^_`\|~`` are allowed, so a space, a colon, a slash, a control character or a non-ASCII letter throws. A control character other than tab (a line break, for example) in a plain header value, or in the example of a matcher or generator. NUL has its own row. | No check. Such a name or value could not cross HTTP: a client library refused it, or it split the message. | Use a token as the name, for example `X-Request-Id`. Remove the control character; tab stays allowed, and non-ASCII text is not rejected (the Pact core answers a request header value with non-ASCII bytes with 500). |
| Header and query values | An array or an object as a header or query value, or a matcher or generator that holds one. A plain `null`, or a matcher that holds `null`, outside a query. A matcher or generator on more than one value of a query parameter. | No check. | Use one plain value, or a matcher, per value. |
| `Content-Type` and bodies | A `Content-Type` matcher or generator with a non-JSON example when there is a body. A plain `Content-Type` that is not a string. A non-JSON `Content-Type` with a body that is not a plain string. | The body was sent as JSON, and the value as text. | Give a JSON example (for `includes`, pass `generate:`), or a plain string `Content-Type`. Use a string body for a non-JSON type. |
| Reserved keys and state parameters | An object key that starts with `pact:` in a body or in provider state parameters. A matcher or generator in provider state parameters. | Keys were written as given. State parameters were `[String: String]`. | Rename the key. Use plain parameter values. |
| Descriptions | The same interaction twice in one `run`. Within one process: a different interaction that reuses a description and the provider state names of another one in the same pact file, or a stateless and a stateful interaction that share a description, in either order. | The core kept the last one silently, or replaced the stateful one. | Give each interaction its own description. |
| Names and directory | An empty consumer or provider name, or one with `/` or NUL. A file name over 255 bytes. A `directory` that is not an absolute file URL, has a base URL, names a host other than `localhost`, has user information, a port, a query or a fragment, or has an encoded `/` or NUL in its path. Two pairs of names that give one file name in a directory, ignoring letter case. | It wrote elsewhere, or relative to the working directory. | Fix the names. Build the URL with `base.appending(path:)`. |
| No interactions | `run` with none. | It used the last `uponReceiving`. | Pass at least one. |
| Completion timeout | The deprecated `run`'s `timeout` is not finite or outside `0 < timeout ≤ 86400`. | Any value. | Pass a timeout in that range, or move to `run(_:body:)` and the test framework's time limit. |

## Pact files

- Every run merges into the file, and a run with `merge: false` has no equivalent. Delete the pact directory before the test run, in a scheme pre-action or a CI step, never from a test. The README explains why and how: [Pact files and parallel test runs](README.md#pact-files-and-parallel-test-runs).
- Several processes can write one file. A description that is reused across processes is not detected.
- The file is written on physical iOS devices too. 1.x skipped the write there. Pass a directory that the app can write.
- The file is written before `run` returns. Nothing is written when `run` throws.

### What the pact file holds

For the same test, a 2.0 pact differs from a 1.x pact in these ways:

- `eachKeyLike` writes a `values` matcher at the map.
- `verification: .exactExample` adds an `equality` matcher beside the generator.
- Date and time generators always write `format`.
- `includes` with `.or` is one regular expression.
- A JSON body gets `Content-Type: application/json` where 1.x wrote no header.
- An array of matchers that 1.x wrapped in `somethingLike` is a plain array, without the array-level `type` rule, because `like` rejects such an array.
- `oneOf` escapes `-` and the other special characters of a regular expression.
- A key that is not a plain identifier is written in bracket form, for example `['3rd_level_nested']`. It is the same location.
- A query integer is written as `42`, not as `"[42]"`, which was a 1.x bug.
- Generators write fixed examples (README, "Matchers and generators") where 1.x wrote random ones; a request and a response of one interaction get the same one. This is not a difference in the contract.
- `metadata.pactSwift.version` names the 2.0 version.

A provider that verifies these pacts sees the same contract, except where a bullet says otherwise: `.exactExample` inside `eachLike` is stricter than 1.x was.

## HTTPS mock servers

- `scheme: .secure` becomes `transport: .https`.
- Trust the mock server's certificate with `MockServer.TrustDelegate`, or call `MockServer.trustCredential(for:)` from your own delegate. It trusts only `127.0.0.1` and the server's port. Send requests to `baseURL`, which uses `127.0.0.1`, not `localhost`. See [HTTPS mock servers](README.md#https-mock-servers).
- With the completion-handler `run`, move to `run(_:body:)`, or keep a delegate of your own.

## Logging

1.x logged through `os_log` when `PACT_ENABLE_LOGGING=all`. 2.0 routes the Pact core's log to standard error, at the level of `PACT_LOG_LEVEL`. `PACT_ENABLE_LOGGING=all` still means `debug`. See [Logging](README.md#logging).

## Provider verification

- Provider verification is the product `PactSwiftVerifier`, with its own import.
- The Pact core's usage tracking is off unless you set `PACT_DO_NOT_TRACK=false`. See [Usage tracking](README.md#usage-tracking).
- `ProviderVerifier` is a struct. `verify(options:)` is `async throws` and returns a `VerificationReport`. It throws a `VerificationError`, or a `CancellationError` when the task was cancelled before the run started (see "From 2.0.0-beta.1"). The `file:`, `line:` and `completionBlock:` parameters and the `Result<Bool, VerificationError>` return value are gone, and nothing calls `XCTFail`.
- `VerificationError.error(String)` becomes `invalidOptions(InvalidOptions)`, `verificationFailed(VerificationReport)`, and `coreFailure(CoreFailure)`; a task cancelled before the run throws `CancellationError`.
- A run that verifies no interaction fails with `verificationFailed`. That includes a directory with no pact for the provider, and a filter that matches nothing or is not a valid regular expression. A run whose JSON report PactSwift cannot read throws `coreFailure`, also when the core returned success, because it cannot tell whether anything was verified.
- `Provider(url:port:)` becomes `Provider(name:url:port:)`. A `.directories` source needs `name`. The URL is split into scheme, host, port and base path. A URL with a query, a fragment or a user name or password is rejected, and so is a `port:` that differs from the URL's port (see "From 2.0.0-beta.1" for the port rules).
- `Options(logLevel:)` and `Options.LogLevel` are gone: set `PACT_LOG_LEVEL`. `Options(requestTimeout:)` is new, with a default of 5 seconds.
- `PactBroker.Either<SimpleAuth, APIToken>` becomes `PactBroker.Authentication`. The cases `.auth` and `.token` are unchanged.
- `PactBroker.VerificationResults(providerVersion:providerTags:)` becomes `VerificationResults(providerVersion:buildURL:)`. The provider tags move to `PactBroker(providerTags:)`, which is deprecated and removed in 3.0, beside the new `providerBranch:` (see "Consumer version selectors"). Publishing with an empty provider version throws. 1.x skipped publishing without a message.
- `WIPPacts(since:providerVersion:)` becomes `PactBroker.WIPPacts(since:)`. The date uses the calendar year. 1.x's week-based year gave the wrong year in late December.
- Every broker source uses the pacts-for-verification request. Several `.states` or `.descriptions` values are one alternation.
- Options are validated before the core runs: an empty provider name or tag, an empty or blank branch, and an IPv6 host, are rejected.
- The broker URL, `stateChangeURL`, each `.urls` URL and `VerificationResults(buildURL:)` must be `http` or `https` with a host and without a user name or password (pass a broker's as `PactBroker(auth:)`). 1.x passed them on unchecked, and the Pact core failed later in its own words, or used the credentials of a `.urls` or state change URL as basic authentication.
- The core prints the verifier's text to standard output.

The broker example of the 1.x README, in 2.0:

<!-- compiled: migration-verifier -->
```swift
// The provider being verified
let provider = ProviderVerifier.Provider(name: "Your API Service Name", port: 8080)

// The Pact broker configuration
let pactBroker = PactBroker(
  url: URL(string: "https://broker.url/")!,
  auth: .token(PactBroker.APIToken("auth-token")),
  providerName: "Your API Service Name"
)

// Verification options
let options = ProviderVerifier.Options(
  provider: provider,
  pactsSource: .broker(pactBroker)
)

// Run the provider verification task; it throws a VerificationError when the provider does not honour the pacts
try await ProviderVerifier().verify(options: options)
```

### Consumer version selectors

2.0 selects consumer versions by branch and by environment, not by tag. The selectors read data that the consumers and the provider put into the broker, so the broker comes first:

1. The consumers publish their pacts with a branch: their CI passes the Pact Broker CLI's `--branch` option when it publishes. A version published earlier with tags only can be given a branch afterwards, without publishing again: `pact-broker create-or-update-version --pacticipant <consumer> --version <version> --branch <branch>`.
2. Each consumer has its main branch set in the broker, for `.mainBranch()`: `pact-broker create-or-update-pacticipant --name <consumer> --main-branch <branch>`.
3. The environments exist in the broker (`pact-broker create-environment --name <environment>`, with `--production` for a production one), and every application, the consumers and the provider, records its deployments and releases with `record-deployment` or `record-release`. The consumers' records serve `.deployed(to:)`, `.released(in:)` and `.deployedOrReleased()`. Deployments can be recorded for existing versions too.
4. Pipelines check with `can-i-deploy --to-environment <environment>` instead of `--to <tag>`. Without provider tags, `--to <tag>` finds no provider version. `--to-environment` answers only once the provider's own deployments are recorded: until then the result is unknown.
5. On a broker with its default settings, a version that has no tag and no branch and is tagged within 10 seconds of being published gets a branch from that first tag (a first tag `prod` gives a branch `prod`), and a consumer's main branch is set when a tag or branch named `develop`, `main` or `master` is first created. Many consumers that publish with tags are therefore migrated already, and others only partly: a version tagged `main` later than 10 seconds after publishing has the main branch set but no branch, so `.mainBranch()` still finds nothing. Check the broker before you add branches by hand.
6. The broker supports branches and environments. Pactflow does. The self-hosted Pact Broker 2.121.0 was tested; no minimum version is claimed, so check an older self-hosted broker before you upgrade. There is no fallback branch in `.branch(_:)`, because brokers before 2.123.0 accept `fallbackBranch` and ignore it; one may be added in a later 2.x release.

No 2.0 selector finds a pact by its tag. With no selectors, the broker verifies the latest pact of each consumer, also when the consumer publishes only with tags (it prefers the main branch, then the latest version tagged with the consumer's main branch name, then the latest pact), and the pacts of versions that are deployed or released. What is lost is targeting a tag such as `production`: until the consumers record their deployments and `.deployed(to:)` takes its place, a provider that relies on such a tag should stay on 1.x. The first run with `providerBranch:` instead of `providerTags:` can also report pacts as pending again, because the broker works out pending status per branch. The Pact documentation's guide to moving from tags to branches and environments describes the steps.

| 1.x | 2.0 |
|---|---|
| `VersionSelector(tag: "main")`, the consumers' main line | `.mainBranch()`, or `.branch("main")` |
| `VersionSelector(tag: "production")`, what is deployed | `.deployed(to: "production")`, `.released(in: "production")` or `.deployedOrReleased()` |
| `VersionSelector(tag: feature, fallbackTag: "main")`, with the provider on a branch of the same name (the only form of `fallbackTag:` that has a 2.0 equivalent) | `[.matchingBranch(), .mainBranch()]` with `PactBroker(providerBranch: feature)` |
| `latest: false` (every version with a tag) | no equivalent |
| `consumer:` | `consumer:`, on every selector |

- `PactBroker(consumerTags:)` becomes `consumerVersionSelectors:`, and `VersionSelector` becomes `PactBroker.ConsumerVersionSelector`, made with a static function. It is not `Codable`. An empty array, the default, leaves the selection to the broker, as `consumerTags: nil` did.
- `providerBranch:` and `providerTags:` are on `PactBroker`. The core sends them when it fetches the pacts, with or without publishing, and puts a published provider version on that branch and those tags. A pact whose interactions were not all verified, because a `filter:` left some out, gets no published result (see the README, "Provider verification"). `.matchingBranch()` needs `providerBranch:`, and so does `includeWIP:` unless you pass provider tags; without them `verify` throws `invalidOptions`.
- `providerTags:` is deprecated and removed in 3.0, because branches and environments have replaced tags in the Pact Broker. It is a separate initialiser, `PactBroker(url:auth:providerName:providerBranch:providerTags:…)`, that warns where it is called. Migrate to `providerBranch:`, record deployments with `record-deployment`, and check with `can-i-deploy --to-environment`.
- `includePending:` is a `Bool` with the default `false`. Drop an explicit `includePending: nil`.

<!-- not compiled: 1.x -->
```swift
let pactBroker = PactBroker(
  url: URL(string: "https://broker.url/")!,
  auth: .token(PactBroker.APIToken("auth-token")),
  providerName: "Your API Service Name",
  consumerTags: [VersionSelector(tag: "main"), VersionSelector(tag: "production")],
  publishResults: PactBroker.VerificationResults(providerVersion: "1.2.3", providerTags: ["main"])
)
```

<!-- compiled: migration-consumer-version-selectors -->
```swift
let pactBroker = PactBroker(
  url: URL(string: "https://broker.url/")!,
  auth: .token(PactBroker.APIToken("auth-token")),
  providerName: "Your API Service Name",
  providerBranch: "main",
  consumerVersionSelectors: [.mainBranch(), .deployed(to: "production")],
  publishResults: PactBroker.VerificationResults(providerVersion: "1.2.3")
)
```

### Pact sources

- `.directories([String])` and `.files([String])` become `.directories([URL])` and `.files([URL])`.
- Each URL must be an absolute file URL. 1.x read a relative path such as `"Pacts"` from the working directory, which is the package under `swift test`, inside DerivedData under Xcode, and the app's container on the simulator. `URL(filePath: "Pacts")` is relative to the working directory too and throws `invalidOptions`, as does a URL that is not a file URL, has user information or a port, has a query or fragment, or has an encoded `/` or NUL in its path. For a file whose name contains `?` or `#`, use `URL(filePath:)`.
- Build the URL from `#filePath`, as for `Pact`'s `directory:`.
- A `.files` or `.directories` pact that declares a Pact plugin throws `invalidOptions` unless `Options(allowPlugins: true)`; 1.x let the core download and run the plugin. `allowPlugins` has no effect for `.broker` and `.urls`: the core fetches those pacts itself and runs any plugin they declare (see SECURITY.md).

<!-- compiled: migration-pact-sources -->
```swift
let pacts = URL(filePath: #filePath)
  .deletingLastPathComponent()
  .appending(path: "Pacts", directoryHint: .isDirectory)
let options = ProviderVerifier.Options(
  provider: .init(name: "Your API Service Name", port: 8080),
  pactsSource: .directories([pacts])
)
```

## Public enums that may gain cases

`PactError`, `PactError.Mismatch.Kind`, `Pact.Transport`, `Interaction.Method`, `PactValue.UUIDFormat` and `PactValue.GeneratorVerification`, and in `PactSwiftVerifier` `ProviderVerifier.VerificationError`, `ProviderVerifier.Options.PactsSource`, `ProviderVerifier.Options.FilterPacts` and `PactBroker.Authentication`, are `@nonexhaustive` (SE-0487). In 1.x, a `switch` over the enums that they replace compiled without `@unknown default:` (`TransferProtocol`, `PactHTTPMethod`, `ExampleGenerator.RandomUUID.Format` and `PactBroker.Either`; `PactError`, `PactError.Mismatch.Kind` and `PactValue.GeneratorVerification` are new). In 2.0 a `switch` over one needs `@unknown default:`, which is an error in the Swift 6 language mode when it is missing. `PactValue.Combine` is closed.

<!-- compiled: migration-unknown-default -->
```swift
private func kindText(_ mismatch: PactError.Mismatch) -> String {
  switch mismatch.kind {
  case .missingRequest:
    "an expected request never arrived"
  case .requestNotFound:
    "a request arrived that no interaction expects"
  case .requestMismatch:
    "a request matched an interaction by method and path, but not in every part"
  case .unknown(let text):
    "a kind that this version names only as \(text)"
  @unknown default:
    "a kind that this version does not know"
  }
}
```

## From 2.0.0-beta.1

Each API that was renamed or reshaped since 2.0.0-beta.1, so that code written for that beta no longer compiles, is a row here. Input that beta.1 accepted and that now throws is in "New checks before a run", and CHANGELOG.md lists every change.

| In 2.0.0-beta.1 | Now |
| --- | --- |
| `verify(options:)` was `async throws(VerificationError)`, and `VerificationError` had a `cancelled` case: `do throws(ProviderVerifier.VerificationError) { … } catch { … }`. | `verify(options:)` is `async throws`. A task cancelled before the run started throws `CancellationError`, and `VerificationError.cancelled` is gone. Write `do { … } catch let error as ProviderVerifier.VerificationError { … } catch is CancellationError { … } catch { … }`, and drop `case .cancelled` from your `switch`. |
| `Provider(name:url:port:)` had `url: URL? = nil` and `port: Int`, so every provider spelt its port out, also with a URL that held it: `.init(url: URL(string: "http://127.0.0.1:8080")!, port: 8080)`. | There are two initialisers: `Provider(name:url:port:)` with a required `url` and an optional `port: UInt16?`, and `Provider(name:port:)` with `port: UInt16`. The port is the URL's port; for a URL without one it is `port:`, else 80 for `http` and 443 for `https`. A `port:` that differs from the URL's port, a port 0, and a port above 65535 in the URL throw `invalidOptions`. `.init()` without a URL and a port no longer compiles. Write `.init(url: URL(string: "http://127.0.0.1:8080")!)`, and convert an `Int` port with `UInt16(exactly: port)`, which is nil for a value outside 0...65535 (`UInt16(port)` traps on one). |
| `PactBroker(url:auth:providerName:…)` required `auth:`, so a broker without authentication had to be given a token or a user name. | `auth:` is `PactBroker.Authentication?` and defaults to nil: `PactBroker(url:providerName:)` sends no `Authorization` header. Code that passes `auth:` compiles unchanged; only a reference to the initialiser as a function value changes type. |
| The cases of `PactError` and `VerificationError` carried loose values: `case .invalidPact(let reason)`, `.invalidInteraction(let description, let reason)`, `.verificationFailed(let mismatches, let bodyError)`, `.coreFailure(let message)` and, for the verifier, `.invalidOptions(let reason)`. In beta.1 `serverStartFailed(code:message:)`, `pactFileWriteFailed(path:code:message:)` and the verifier's `coreFailure(code:message:)` carried loose values too. | Each carries one struct, so that it can gain properties in 2.x: `.invalidPact(let failure)` with `failure.reason`, `.invalidInteraction(let failure)` with `failure.interactionDescription` and `failure.reason`, `.verificationFailed(let failure)` with `failure.mismatches` and `failure.bodyError`, `.coreFailure(let failure)` with `failure.message`, and `.invalidOptions(let failure)` with `failure.reason`. A pattern that binds no value (`case .invalidPact:`) and `description` are unchanged, and every message text is unchanged. The structs are `PactError.InvalidPact`, `InvalidInteraction`, `VerificationFailure` and `CoreFailure`, and `ProviderVerifier.VerificationError.InvalidOptions`; the other three carry `PactError.StartFailure`, `PactError.WriteFailure` and `ProviderVerifier.VerificationError.CoreFailure`. |
| Nine small types were top level: `HTTPMethod`, `ProviderState`, `Transport`, `UUIDFormat`, `GeneratorVerification`, `Mismatch`, `MockServerTrustDelegate`, `ConsumerVersionSelector` and `WIPPacts`. | They are nested in the type they belong to, with no typealias at the old name: `Interaction.Method`, `Interaction.ProviderState`, `Pact.Transport`, `PactValue.UUIDFormat`, `PactValue.GeneratorVerification`, `PactError.Mismatch` (with `Mismatch.Kind` and `Mismatch.Detail` inside it), `MockServer.TrustDelegate`, `PactBroker.ConsumerVersionSelector` and `PactBroker.WIPPacts`. Only the spelling of the name changes: `.get`, `.https` and `.mainBranch()` still work where the type is inferred, and a type annotation, an `import`-qualified name such as `PactSwift.HTTPMethod`, or a `switch` that names the type needs the new name. `Interaction.Method` no longer clashes with another module's `HTTPMethod`. |

## Removed without replacement

- The Objective-C API: `PFMockService`, the `Objc*` matcher and generator classes and enums (including `ObjcUUIDFormat` and the misspelt `OjbcDateTimeExpression`), `ObjCProviderState`, `objCGiven`, `objCWithRequest` and `objCWillRespondWith`, and `@objc` on `Interaction`, `PactHTTPMethod` and `TransferProtocol`.
- Linux, tvOS and Carthage.
- The API that was tied to XCTest: the `file:` and `line:` parameters, `ErrorReportable`, `FileString`, `XCTFail` reporting, `run`'s `timeout:` (except in the deprecated form) and the start retry.
- `PACT_OUTPUT_DIR` and the default directories.
- `MockService.uponReceiving` and `verify:`.

The test-by-test record of what changed is in `Tests/MIGRATION-MAP.md`.
