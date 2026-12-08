<p align="center">
  <img src="Documentation/images/pact-swift.png" alt="PactSwift" width="200">
</p>

# PactSwift

> **2.0 is in beta.** Depend on an exact beta version (see Installation). PactSwift 1.x is maintained upstream at [surpher/PactSwift](https://github.com/surpher/PactSwift); this repository does not maintain it.

PactSwift writes [Pact](https://docs.pact.io) contract files from Swift tests on Apple platforms, with the Pact core's mock server running in the test process, and verifies providers against pact files. It writes Pact specification V3. Moving from 1.x? See [MIGRATION.md](MIGRATION.md).

## Requirements

- Xcode 27.2 or later, the version CI tests with. The package manifest is `swift-tools-version:6.4`, and an Xcode whose Swift is older than 6.4 cannot read it.
- Deployment targets iOS 17 and macOS 14 or later.
- arm64 only: Apple silicon Macs, the arm64 iOS simulator and iOS devices.
- Not supported: Intel Macs, x86_64 simulators, Linux, tvOS, watchOS, visionOS and Mac Catalyst. The Pact core is an xcframework with `macos-arm64`, `ios-arm64` and `ios-arm64-simulator` slices only.

A simulator build that includes x86_64, such as a Release build for `generic/platform=iOS Simulator`, fails to link. Build with `ARCHS=arm64`, or set `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.

What is tested: CI builds and tests on macOS with Xcode 27.2 and on an iOS 27.2 simulator, builds for an iOS device, and compiles a client package at the iOS 17 and macOS 14 floors. Each release is also run once on an iOS 17 simulator. macOS 14 itself cannot run Xcode 27, so the macOS floor is checked by compiling only.

Use PactSwift in test targets.

## Installation

PactSwift is a Swift package, and SwiftPM is the only way to get it. In your `Package.swift`, depend on an exact version and add the products to a test target:

<!-- not compiled: manifest -->
```swift
dependencies: [
  .package(url: "https://github.com/nmcc24/PactSwift.git", exact: "2.0.0-beta.1"),
],
targets: [
  .testTarget(
    name: "MyAppTests",
    dependencies: [
      .product(name: "PactSwift", package: "PactSwift"),
      .product(name: "PactSwiftVerifier", package: "PactSwift"),  // only if you verify a provider
    ]
  ),
]
```

SwiftPM resolves a prerelease only when the requirement names one, so `from: "2.0.0"` does not pick a beta. Change `2.0.0-beta.1` to the latest beta, which is on the [Releases page](https://github.com/nmcc24/PactSwift/releases).

In Xcode, choose File › Add Package Dependencies…, enter the package URL, choose "Exact Version", and add the products to the test target only.

### Package identity

SwiftPM names a package by the last part of its URL. This package and upstream's 1.x are both `pactswift`, so one dependency graph cannot hold both. Remove a 1.x dependency, yours or one that another package brings in, before you add 2.0.

`Package.swift` honours the environment variable `PACTSWIFT_FFI_PATH` only in a PactSwift clone where `Scripts/build-pact-ffi` (or the downloaded workflow artifact) has filled `build/pact-ffi`. It is for PactSwift's maintainers (see [CONTRIBUTING.md](CONTRIBUTING.md)). A build that resolves PactSwift by URL (SwiftPM or Xcode makes the checkout) ignores it, whatever its value, and always links the released, checksummed Pact core.

## Quick start

An interaction describes one request and the response that the provider gives to it. `Pact.run` serves the interactions from a mock server for the length of the body you pass, checks that exactly the expected requests arrived, and writes the pact file. `pactDirectory` is where the pact file goes; choose it as shown in [Pact files and parallel test runs](#pact-files-and-parallel-test-runs) below.

### Swift Testing

<!-- compiled: quick-start-swift-testing -->
```swift
import Foundation
import PactSwift
import Testing

@Suite(.timeLimit(.minutes(1)))
struct UserPactTests {
  struct User: Decodable {
    let id: Int
    let name: String
  }

  @Test func fetchesAUser() async throws {
    let interaction = Interaction("a request for user 1")
      .given("user 1 exists")
      .withRequest(method: .get, path: "/users/1")
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: ["id": .integerLike(1), "name": .like("Mary")]
      )
    let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)

    try await pact.run(interaction) { server in
      let (data, _) = try await URLSession.shared.data(from: server.baseURL.appending(path: "users/1"))
      let user = try JSONDecoder().decode(User.self, from: data)
      #expect(user.id == 1)
      #expect(user.name == "Mary")
    }
  }
}
```

In a real app the request goes through your API client, not through `URLSession` directly.

### XCTest

<!-- compiled: quick-start-xctest -->
```swift
import Foundation
import PactSwift
import XCTest

final class UserPactXCTests: XCTestCase {
  struct User: Decodable {
    let id: Int
    let name: String
  }

  override func setUp() {
    super.setUp()
    executionTimeAllowance = 60
  }

  func testFetchesAUser() async throws {
    let interaction = Interaction("a request for user 2")
      .given("user 2 exists")
      .withRequest(method: .get, path: "/users/2")
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: ["id": .integerLike(2), "name": .like("Joe")]
      )
    let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)

    try await pact.run(interaction) { server in
      let (data, _) = try await URLSession.shared.data(from: server.baseURL.appending(path: "users/2"))
      let user = try JSONDecoder().decode(User.self, from: data)
      XCTAssertEqual(user.id, 2)
      XCTAssertEqual(user.name, "Joe")
    }
  }
}
```

The `executionTimeAllowance = 60` in the example applies only when test timeouts are enabled; `swift test` ignores it (see [Errors](#errors)). In a test target with `MainActor` default isolation, declare an `XCTestCase` subclass `nonisolated` (its inherited initializers are nonisolated) and mark the test methods that use main-actor state `@MainActor`.

Failures are thrown at `try await`, so they are reported the same way under both frameworks. PactSwift never calls `XCTFail`.

`run` returns what the body returns, writes the pact file before it returns, and stops the mock server on every path.

## Interactions

`Interaction` is a value. Build one with `given(_:_:)`, `withRequest(method:path:query:headers:body:)` and `willRespondWith(status:headers:body:)`, and keep the result: each builder returns a changed copy. Nothing throws until you pass the interactions to `run`, which throws `PactError.invalidInteraction` naming the problem. Pass several interactions to one `run` as `run(a, b)` or `run([a, b])`. A request path is matched exactly as the client sends it, percent-encoded (`/a%20b`, `/caf%C3%A9`): a `?` or `#` in a plain path, or in the example of a matcher at the path, throws, so give query parameters as `query:`.

### Matchers and generators

A value in a request or response is a `PactValue`. Plain values are literals (`"text"`, `1`, `true`, arrays, dictionaries) or `.string(_:)`, `.int(_:)`, `.double(_:)`, `.decimal(_:)`, `.bool(_:)`, `.array(_:)`, `.object(_:)` and `.null`. Matchers and generators are static functions on `PactValue` that nest anywhere inside them:

| Function | What it does |
|---|---|
| `like(_:)` | Matches by type, with the argument as the example. |
| `eachLike(_:min:max:count:)` | Matches an array whose elements all look like the argument. |
| `integerLike(_:)` | Matches any integer. |
| `decimalLike(_:)` | Matches any decimal number. Takes a `Decimal`, an `Int` or a `Double`. |
| `equalTo(_:)` | Matches only a value equal to the argument. |
| `matchNull()` | Matches `null`. |
| `regex(_:example:)` | Matches a string against a pattern. The whole value must match. |
| `includes(_:combine:generate:)` | Matches a string that contains the given substrings: all of them (`.and`) or any of them (`.or`). |
| `oneOf(_:)` | Matches one of the given strings, numbers or booleans. |
| `eachKeyLike(_:)` | Matches an object whose values all look like the entries of the map. |
| `fromProviderState(_:example:)` | Takes the value from a provider state parameter, such as `${userId}`. |
| `randomInt(min:max:verification:)` | A random integer. `min` and `max` are `Int32`. |
| `randomDecimal(digits:)`, `randomHexadecimal(digits:)` | A random decimal or hexadecimal number with the given number of digits. |
| `randomString(size:)`, `randomString(regex:example:)` | A random string of a size, or one that matches a pattern. |
| `randomUUID(format:)`, `randomBool()` | A random UUID in one of four formats, or a random boolean. |
| `randomDate(format:)`, `randomTime(format:)`, `randomDateTime(format:)` | A random date, time, or date and time. |
| `dateTime(format:example:)`, `dateTimeExpression(_:format:)` | A date and time with a fixed example, or one from an expression such as `today + 1 day`. |

Every generator also takes `verification:`. Here are several of them in one interaction:

<!-- compiled: matchers-example -->
```swift
let order: PactValue = [
  "id": .randomUUID(),
  "reference": .regex("[A-Z]{3}-[0-9]{4}", example: "ABC-1234"),
  "status": .oneOf(["new", "paid", "shipped"]),
  "note": .includes(["paid"], generate: "Order is paid"),
  "quantity": .integerLike(2),
  "total": .decimalLike(12.5),
  "items": .eachLike(["sku": .like("A-100"), "price": .decimalLike(4.25)], min: 1),
  "createdAt": .randomDateTime(format: "yyyy-MM-dd'T'HH:mm:ssXXX"),
  "customerId": .fromProviderState("${customerId}", example: 100),
  "discount": .matchNull(),
  "labels": .eachKeyLike(["colour": "red"]),
  "express": .randomBool(),
]
let interaction = Interaction("a request for order 17")
  .given("order 17 exists")
  .withRequest(method: .get, path: "/orders/17")
  .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: order)
```

A generator makes the provider return a value of the example's type, not the example itself. Pass `verification: .exactExample` to make the provider return the example exactly, as 1.x did. A `.regex` is checked against its example with the Pact core's own matcher before the server starts, as a whole-value match. The documentation comment of each function gives its limits.

Each generator function (`randomInt`, `randomDecimal`, `randomHexadecimal`, `randomString`, `randomUUID`, `randomBool`, `randomDate`, `randomTime`, `randomDateTime`, `dateTimeExpression`) writes the same example into the pact file on every run, so the file, and the pact version that a Pact Broker records, changes only when the contract does. The Pact core still generates a fresh value at run time, so your client receives a new value on each call, and the provider is verified as before. These are the examples:

| Generator | Example in the pact file |
|---|---|
| `randomInt(min:max:)` | `min`, so `randomInt()` gives `0` |
| `randomDecimal(digits:)` | the first `digits` digits of `123456789` with the point after the first: `1.0` for 1 digit, `1.23456` for the default 6, `1.23456789` for 9 |
| `randomHexadecimal(digits:)` | the first `digits` characters of `0123456789ABCDEF`, repeated when there are more: `01234567` for the default 8 |
| `randomString(size:)` | the first `size` characters of `a` to `z`, `A` to `Z` and `0` to `9`, repeated when there are more: `abcdefghijklmnopqrst` for the default 20 |
| `randomString(regex:example:)` | your `example` |
| `randomUUID(format:)` | `00000000-0000-4000-8000-000000000000` in the format, such as `00000000000040008000000000000000` for `.simple` |
| `randomBool()` | `true` |
| `randomDate(format:)`, `randomTime(format:)`, `randomDateTime(format:)` | 2000-02-03T16:05:06.5Z in the format, formatted in UTC: `2000-02-03`, `16:05:06Z` and `2000-02-03T16:05:06Z` by default |
| `dateTimeExpression(_:format:)` | the same instant, not the expression applied to it |
| `dateTime(format:example:)` | your `example` |

1.x wrote random examples, so the first 2.0 run changes every generated example once. A request and a response of one interaction get the same example, and so do two generators of one kind. Where the pact file must hold distinct or realistic values, use `.like`, `.regex(_:example:)` or `dateTime(format:example:)`. With `verification: .exactExample` in a request, your client must send the example from the table, while the provider receives a freshly generated value.

A generator function at the request path, including `dateTime(format:example:)`, also inside a matcher, throws `PactError.invalidInteraction` naming it. The mock server matches the path by equality on the example, and the provider is sent a newly generated path, so the interaction could not pass both sides. Use `.regex(_:example:)` for a path your client builds, or `.fromProviderState(_:example:)` when the provider supplies the value.

### Request and response bodies

A plain `Content-Type` header decides how a body is sent. A JSON type (`application/json`, `application/*+json` or `application/graphql`) takes any value, and the Pact core reads matchers in it. Any other type needs a plain string body, which is sent as written, and matchers do not apply. Without a `Content-Type`, a body is JSON, and PactSwift writes `Content-Type: application/json` for it.

Send a `Content-Type` with every request that has a body. Without one, `URLSession` sends `application/x-www-form-urlencoded`, and the Pact core reports a body type mismatch.

Known limit: the Pact core reads an XML or form-urlencoded body whose text looks like JSON as JSON, so it can change it. 2.x does not fix this, because a fix would change the pact files that existing tests write. Keep such bodies out of pacts, or use `text/plain` where the provider accepts it. PactSwift does not test XML bodies.

### Dates and times

The date and time generators accept a subset of the date-format letters. The documentation comments of `randomDate(format:)`, `randomTime(format:)` and `randomDateTime(format:)` list them, and any other letter or width throws `invalidInteraction` naming it. Three letters that Foundation accepts are refused on purpose, because the Pact core writes them differently and the example in the pact file would not match your own formatter: `Y` (the core writes the calendar year, so write `y`), and `e` and `c` (the core numbers weekdays from Monday, Foundation from Sunday, so write the name with `E` or `EEEE`).

The example written into the pact file is formatted in UTC, so it does not depend on the machine's time zone. The examples of `randomDate`, `randomTime`, `randomDateTime` and `dateTimeExpression` are 2000-02-03T16:05:06.5Z, formatted in UTC; `dateTime(format:example:)` keeps the one that you give. At run time the Pact core generates the value in the time zone of the machine that runs the test (the simulator uses the Mac's), so your client receives local times. Use an offset letter (`XXX`, `XXXXX` or `Z`) when the client needs an instant: a literal `'Z'` in the format only labels a local time as UTC.

Offsets from -12:00 to +14:00 work with the Pact core that PactSwift bundles, in a value that your app sends to the mock server, in a value that a provider returns to `PactSwiftVerifier`, and in a value that the core generates on a machine in New Zealand, Fiji, Tonga, Samoa or Kiribati. Upstream's `pact_models` 1.3.18 reads offset hours only up to 11, so PactSwift's core is built with one patch for it; THIRD_PARTY_NOTICES and the release notes of the core name it. A provider that another Rust-core verifier checks (`pact_verifier_cli`, or another wrapper of the FFI library, up to at least libpact_ffi 0.5.14 and `pact_verifier_cli` 1.5.2) still rejects offsets of 12 hours or more on the provider side until upstream fixes `pact_models`. Such a provider needs an offset below 12 hours in the values it sends, for example UTC.

`dateTime(format:example:)` keeps the example in the file, and the core still generates the current time at run time, as in 1.x. `dateTimeExpression` is not checked before the run: with a mistyped expression the core keeps the example (2000-02-03T16:05:06.5Z, formatted in UTC) and logs a warning.

## Errors

Every failure is thrown from `run`. A failure of the pact is a `PactError`: `invalidPact`, `invalidInteraction`, `serverStartFailed`, `verificationFailed`, `pactFileWriteFailed` or `coreFailure`. Every case carries one struct (`PactError.InvalidPact`, `InvalidInteraction`, `StartFailure`, `VerificationFailure`, `WriteFailure` and `CoreFailure`). An error that the body throws comes back unchanged, so `#require`, `XCTSkip`, `XCTUnwrap` and `#expect(throws:)` work in the body.

There is one exception. When the mock server received a request that no interaction expects, or that did not match, `run` throws `verificationFailed` carrying the body's error and the mismatches, because that request is usually the cause. Nothing is written when `run` throws.

`PactError` may gain cases in 2.x, so a `switch` over it needs `@unknown default:`:

<!-- compiled: pact-error-switch -->
```swift
private func explain(_ error: PactError) -> String {
  switch error {
  case .invalidPact(let failure):
    "invalid pact: \(failure.reason)"
  case .invalidInteraction(let failure):
    "invalid interaction '\(failure.interactionDescription)': \(failure.reason)"
  case .serverStartFailed(let failure):
    "the mock server did not start (\(failure.code)): \(failure.message)"
  case .verificationFailed(let failure):
    "\(failure.mismatches.count) mismatches; the body threw \(failure.bodyError.map { "\($0)" } ?? "nothing")"
  case .pactFileWriteFailed(let failure):
    "the pact file \(failure.path) was not written: \(failure.message)"
  case .coreFailure(let failure):
    "the Pact core failed: \(failure.message)"
  @unknown default:
    "a failure that this version does not know: \(error)"
  }
}
```

Each of these structs may gain properties in 2.x, and none has a public initialiser; `catch PactError.serverStartFailed(let failure) where failure.code == -3` reads one. `InvalidInteraction` names the interaction as `interactionDescription`, and `VerificationFailure` holds `mismatches` and `bodyError`. Code -3 means the port could not be bound or TLS could not be set up. On macOS, a test bundle hosted by an app with App Sandbox needs the network entitlements `com.apple.security.network.server` and `com.apple.security.network.client` in the host app; without them a mock server can fail to start with -3. `failure.coreReason` holds the reason the Pact core logged, such as `Operation not permitted (os error 1)` for a missing entitlement or `Address already in use (os error 48)`. Code -4 means the Pact core panicked, which can make every later start in the process fail: look at the first test that failed.

`run` has no time limit of its own. Under Swift Testing, use `.timeLimit`, which Swift Testing enforces under `swift test` and in Xcode (in whole minutes). XCTest's `executionTimeAllowance` is enforced only when test timeouts are on: the test plan's Test Timeouts setting, or `xcodebuild … -test-timeouts-enabled YES`. It is rounded up to whole minutes, and `swift test` never enforces it, so under `swift test` an XCTest test has no per-test limit: rely on the CI step's timeout, or write the test with Swift Testing. For the Pact core's log, see Logging below.

## Pact files and parallel test runs

Every `Pact.run` merges its interactions into the pact file, `<consumer>-<provider>.json` in the directory you pass. Several test processes can write the same file at the same time: the Pact core locks the file for each write, so no write is lost to a concurrent one. This matters even without parallel testing: `swift test` runs XCTest and Swift Testing in separate processes.

Give each interaction a description of its own. The checks for a reused description run within one process only. Across processes, the later write replaces an interaction with the same description and provider-state names, and an interaction without provider states replaces one with states and the same description, and nothing reports it. `swift test --parallel` runs every XCTest test in a process of its own, so there nothing detects a reuse between XCTest tests.

Because every run merges, an interaction that a test renames or removes stays in the file. To start a test run from an empty file, delete the pact directory **before** the run, outside the tests. A test cannot do it, because it cannot tell whether another process of the same run has already written.

Build the directory from the test file's path, with `#filePath`, so it is the same on every run and on the iOS simulator (see below). Here it is a `Pacts` folder next to the test file:

<!-- compiled: pact-directory -->
```swift
let pactDirectory = URL(filePath: #filePath)
  .deletingLastPathComponent()
  .appending(path: "Pacts", directoryHint: .isDirectory)
let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)
```

The examples below assume that folder is `Tests/MyAppTests/Pacts` in a Swift package, or `MyAppTests/Pacts` in an app project. Add it to `.gitignore`, or the file of an earlier run is committed, and deleting the folder shows up as a change.

In CI, delete it in a step before the tests:

```yaml
- name: Delete the pact files of earlier runs
  run: rm -rf Tests/MyAppTests/Pacts
- name: Test
  run: swift test --parallel
```

In Xcode, delete it in a pre-action of the scheme's Test action: **Product › Scheme › Edit Scheme… › Test › Pre-actions › + › New Run Script Action**. Under **Provide build settings from**, pick the test target, so `SRCROOT` is set. In an app project, `SRCROOT` is the folder that holds the `.xcodeproj`:

```sh
exec >"${TMPDIR:-/tmp}/pact-clean.log" 2>&1
date
rm -rf "${SRCROOT:?}/MyAppTests/Pacts"
echo "deleted ${SRCROOT}/MyAppTests/Pacts"
```

`${SRCROOT:?}` stops the script when no build settings were picked, instead of deleting `/MyAppTests/Pacts`. A pre-action shows no output and its failure does not stop the tests, so the log is the place to look: it ends with `deleted …` when the folder was deleted. Check once that the folder is gone after a run. A run from an `.xctestrun` file (`xcodebuild test-without-building -xctestrun`) runs no pre-action, so use the CI step there.

In a Swift package's scheme, `SRCROOT` is empty in a pre-action (and so are `PROJECT_DIR` and `SOURCE_ROOT`), but `WORKSPACE_PATH` is set, to `<package folder>/.swiftpm/xcode/package.xcworkspace`. The pre-action's working directory is the temporary directory, so build the path from `WORKSPACE_PATH`. Here the folder is `Tests/MyAppTests/Pacts` in the package:

```sh
exec >"${TMPDIR:-/tmp}/pact-clean.log" 2>&1
date
root="${WORKSPACE_PATH%/.swiftpm/xcode/package.xcworkspace}"
[ "$root" != "$WORKSPACE_PATH" ] || { echo "unexpected WORKSPACE_PATH: '$WORKSPACE_PATH'"; exit 1; }
rm -rf "${root:?}/Tests/MyAppTests/Pacts"
echo "deleted ${root}/Tests/MyAppTests/Pacts"
```

The check stops the script when `WORKSPACE_PATH` is empty or is not the package's own workspace (the package is open inside another workspace or project), instead of deleting somewhere else, or reporting a folder it did not delete; `${root:?}` is a second guard for the empty case.

On the iOS simulator, do not use the temporary directory: it does not survive to the next test run, and with parallel testing not even to the end of the run. A directory built from `#filePath` is a path on the Mac, and keeps the file. That needs the tests to run where they were built, with the source tree writable: a macOS test host with App Sandbox cannot write there (use its container's temporary directory, which survives on macOS), and a build on one machine that is tested on another has no such path. On a physical device, use a directory the app can write, such as the temporary directory, and copy the file off the device after the run.

Running one test from Xcode runs the pre-action and then writes only that test's interactions, so the file is complete only after a full run.

Read or upload the pact files only after the test run has finished. During a write, the file can briefly be empty. A run that is killed during a write can leave an empty file, from which the next write starts again, or a partial file, to which every later write fails with `PactError.pactFileWriteFailed` until the directory is deleted.

## HTTPS mock servers

Pass `transport: .https` to `Pact`. The Pact core makes a self-signed certificate for each mock server. It names `localhost`, and no certificate authority signs it, so no client trusts it by default. Send requests to `server.baseURL`, which uses `127.0.0.1`, and trust the certificate with `MockServer.TrustDelegate(server:)` in a session made with `URLSession(configuration:delegate:delegateQueue:)`. If you have a delegate of your own, call `server.trustCredential(for:)` from it. Use them only inside the body: after `run` returns, the port may belong to another process.

<!-- compiled: https-trust -->
```swift
@Test func fetchesAUserOverHTTPS() async throws {
  let interaction = Interaction("a request for user 3")
    .given("user 3 exists")
    .withRequest(method: .get, path: "/users/3")
    .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: ["id": .integerLike(3)])
  let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory, transport: .https)

  try await pact.run(interaction) { server in
    let session = URLSession(
      configuration: .ephemeral,
      delegate: MockServer.TrustDelegate(server: server),
      delegateQueue: nil
    )
    defer { session.finishTasksAndInvalidate() }
    let (_, response) = try await session.data(from: server.baseURL.appending(path: "users/3"))
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
  }
}
```

A session holds its delegate strongly, so the example ends the session with `finishTasksAndInvalidate()`; do the same when you copy it. The deprecated completion-handler `run` gives only a `URL`, so it cannot use these: use `run(_:body:)` for an https mock server.

## Provider verification

Provider verification is the `PactSwiftVerifier` product, separate from `PactSwift`, so an app that only writes consumer pacts never builds it. Add it to your provider test target and verify pacts from a Swift Testing (or XCTest) test:

<!-- compiled: verifier-quick-start -->
```swift
import Foundation
import PactSwiftVerifier
import Testing

/// Runs where the provider runs: set USERS_PROVIDER_PORT to its port on 127.0.0.1.
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["USERS_PROVIDER_PORT"] != nil),
  .timeLimit(.minutes(5))
)
struct UsersProviderVerificationTests {
  @Test func verifiesTheUsersProvider() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["USERS_PROVIDER_PORT"].flatMap { Int($0) })
    let pacts = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .appending(path: "Pacts", directoryHint: .isDirectory)
    let options = ProviderVerifier.Options(
      provider: .init(name: "Users API", url: URL(string: "http://127.0.0.1:\(port)")!),
      pactsSource: .directories([pacts])
    )
    // Throws a VerificationError, which fails the test, when the provider does not honour the pacts.
    try await ProviderVerifier().verify(options: options)
  }
}
```

A run that verifies no interaction (an empty directory, a provider name that no pact has, a filter that selects nothing) fails too. `Provider(name:)` is the provider's name as written in the pacts, and a directory source requires it. The provider's port is the port of its URL; a URL without one uses `port:` when you pass it, else 80 for `http` and 443 for `https`, and a `port:` that differs from the URL's port throws `invalidOptions`. `Provider(name:port:)` takes the port alone, and the core then calls `http://localhost:<port>`. Without `USERS_PROVIDER_PORT` the test is skipped. `.directories` and `.files` take absolute file URLs. Built from `#filePath`, as here, the URL finds the pacts under `swift test`, in Xcode and on the simulator alike, but not on a physical device, where `#filePath` names a path on the Mac that built the test. A URL that is not an absolute file URL throws `invalidOptions`, as does one with user information, a port, a query or fragment, or an encoded `/` or NUL (see MIGRATION.md, "Pact sources"). The provider URL, the broker URL, `stateChangeURL`, `.urls` and the build URL must be `http` or `https` with a host, and none of them may hold a user name or password: pass a broker's as `PactBroker(auth:)`. Every verifier URL with a user name or password throws `invalidOptions`, and no `invalidOptions` message prints a URL. The Pact core's own output, which `verificationFailed` and `coreFailure` include, can name the broker and pact URLs, so do not put a secret in the path or query of a URL.

A Pact broker is a pacts source too: `PactBroker(url:auth:providerName:…)`, with `.token(PactBroker.APIToken(…))` or `.auth(PactBroker.SimpleAuth(…))`. A broker that needs no authentication takes `auth: nil`, which is the default, and sends no `Authorization` header. `consumerVersionSelectors:` chooses the consumer versions to verify by branch or environment, such as `.mainBranch()`, `.matchingBranch()` or `.deployedOrReleased()` (see [consumer version selectors](https://docs.pact.io/selectors)); without them the broker uses its default. They find only pacts that the consumers published with a branch, or versions whose deployments are recorded. `providerBranch:` names the provider's branch, which `.matchingBranch()` needs, as do WIP pacts unless you pass the deprecated `providerTags:`. Give it `publishResults: PactBroker.VerificationResults(providerVersion:…)` to publish the outcome. The Pact core publishes the result of a pact only when every interaction of that pact was verified. A run whose `filter:` (`.noState`, `.states` or `.descriptions`) leaves out at least one interaction of a pact therefore publishes nothing for that pact: the verification still passes, and the core writes "Cannot publish verification for <consumer> as not all interactions have been verified" into `VerificationReport.output`. Publish from a run without such a filter. `.consumers` and a filter that selects every interaction of the pact still publish.

<!-- compiled: verifier-broker -->
```swift
let broker = PactBroker(
  url: URL(string: "https://broker.example.com")!,
  auth: .token(PactBroker.APIToken("a-broker-token")),
  providerName: "Users API",
  providerBranch: "main",
  consumerVersionSelectors: [.mainBranch(), .matchingBranch(), .deployedOrReleased()],
  publishResults: PactBroker.VerificationResults(providerVersion: "1.2.3")
)
let options = ProviderVerifier.Options(
  provider: .init(name: "Users API", url: URL(string: "http://127.0.0.1:8080")!),
  pactsSource: .broker(broker)
)
```

`verify(options:)` is `async throws`. It throws a `ProviderVerifier.VerificationError`: `invalidOptions` (with `reason`), `verificationFailed(VerificationReport)` or `coreFailure`. It throws `CancellationError` when the task was cancelled before the run started, so catch that apart: `catch let error as ProviderVerifier.VerificationError { … } catch is CancellationError { … }`.

## Logging

The Pact core logs to standard error. Set `PACT_LOG_LEVEL` to `trace`, `debug`, `info`, `warn`, `error` (the default) or `off`, in the scheme's Test environment or in the shell. The variable that 1.x used, `PACT_ENABLE_LOGGING=all`, still means `debug`. The verifier also prints its own text to standard output during a run.

At `debug` or `trace`, the Pact core logs each pact source of a verification, including the first four characters and the length of a broker password or token (all of it when it has four characters or fewer). Use those levels only where nobody else reads the log. Printing a `PactBroker` or `ProviderVerifier.Options` shows `<redacted>` for the password and token given to `PactBroker(auth:)`. A URL prints as written, including a user name or password in it (`print(options)` shows it), so pass broker credentials only as `PactBroker(auth:)`.

PactSwift also keeps the core's ERROR lines in the core's memory, to say why a mock server did not start. `PACT_LOG_LEVEL=off` silences standard error, not that copy. The lines are kept in three places:

- A mock server's lines are emptied at its cleanup.
- A verification's lines are emptied after the verification.
- Lines logged outside both go to a shared "global" buffer, which is emptied only when a mock server starts. In a process that only verifies, they stay until the process exits (a few lines at most).

## Usage tracking

The Pact core can send an anonymous usage event to `google-analytics.com`. PactSwift turns that off. At its first call into the core, it sets `PACT_DO_NOT_TRACK=true` in the test process, unless the value the core reads is `true` or `false` already. The core reads `PACT_DO_NOT_TRACK`, and `pact_do_not_track` only when the upper-case name is not set. One variable gates both send paths:

- Provider verification: after every verification the core posts an event with the application name and version, the operating system and architecture, a flag for CI, the core version, a hash of the host name and the number of interactions verified. The request is awaited inline and has no timeout.
- Plugin loading: the plugin driver posts its own event when a plugin loads, for example when a verified pact declares a plugin.

The consumer side does not send today: the core's mock-server cleanup returns before it sends, because PactSwift calls it from a thread without a tokio runtime.

The variable is visible to the rest of the test process and, from the first call on, to its child processes. PactSwift decides once. If your code unsets the variable or changes it to something other than `true` or `false` after the first call into the core, the core's tracking is on again for later verifications, and PactSwift does not write the variable a second time.

To let the core send its events, set `PACT_DO_NOT_TRACK=false`, exactly that value in lower case, or `pact_do_not_track=false` when `PACT_DO_NOT_TRACK` is not set, in the scheme's Test environment or in the shell:

```sh
PACT_DO_NOT_TRACK=false swift test
```

Any other value, `1`, `TRUE` and `yes` included, leaves tracking off. An empty `PACT_DO_NOT_TRACK` is replaced by `true`, even if `pact_do_not_track` is `false`.

## Pact plugins

PactSwift's consumer side never writes pacts that need a Pact plugin. A pact from elsewhere can declare one, and verifying it makes the Pact core download and run the plugin. PactSwift refuses such pacts from files and directories unless `ProviderVerifier.Options(allowPlugins: true)`. For `.broker` and `.urls`, `allowPlugins` has no effect: PactSwift cannot check those pacts, and the core downloads and runs any plugin they declare. See [SECURITY.md](SECURITY.md).

## Versioning and support

PactSwift follows semantic versioning. In 2.x releases the deployment targets stay iOS 17 and macOS 14 and the architecture stays arm64: raising them waits for 3.0. A 2.x minor release may require a newer Xcode, or raise the package's `swift-tools-version`; the changelog announces such a change one release ahead. Enums marked `@nonexhaustive` may gain cases in a minor release, so a `switch` over one needs `@unknown default:`. A 2.x minor release may also add a check that throws before the run for input that can never work, such as a path the mock server could never match; it only stops a test that would fail anyway, and the changelog lists it. Once the Pact core can refuse plugins ([pact-foundation/pact-plugins#129](https://github.com/pact-foundation/pact-plugins/issues/129)), a 2.x minor release may make `allowPlugins: false` apply to `.broker` and `.urls` sources too. The deprecated completion-handler `run` stays in every 2.x release and is removed in 3.0. From 2.0.0 on, CI compares each change with the public API of the latest 2.x release.

Support covers the latest 2.x release only (during the beta, the latest beta; see [SECURITY.md](SECURITY.md)). 1.x is upstream's.

## Migrating from 1.x

PactSwift 2.0 is a rewrite, and a test written for 1.x needs changes. [MIGRATION.md](MIGRATION.md) lists every change that you have to act on, with 1.x and 2.0 side by side, and the steps to follow.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## License

See [LICENSE.md](LICENSE.md). The Pact core binary that PactSwift links is built from third-party Rust crates; [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) lists them with their licences. PactSwift 2.0 is a rewrite of [PactSwift](https://github.com/surpher/PactSwift) 1.x, from which it keeps the logo.
