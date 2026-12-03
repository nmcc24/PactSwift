# Execution brief: integration tests for the provider verifier (follow-up to PR #45)

Audience: a Sonnet executor, with the orchestrator running the Mac checks on nmcc24's Mac. Planning base: `8a635ec` (head of #45 on current `main`, read only). Nothing in this brief is code to copy blindly: the executor has no Swift toolchain, CI and the Mac are the compiler.

## 0. Why, and what this closes

Today every verifier test uses a pact written by hand (`Tests/PactSwiftVerifierTests/Support/Pacts.swift`) and a provider that is a test stub (`Support/StubServer.swift`). No test proves that a pact written by a PactSwift consumer test verifies, or fails usefully, against a provider that behaves like an app. No consumer package uses `PactSwiftVerifier` for real, no run talks to a real Pact Broker, published results go nowhere, and an https provider is never tried.

This brief splits the work in two PRs so the round trip is never blocked by broker infrastructure:

- **PR A (required, owner request):** a consumer-to-provider round trip in the client package, on macOS (debug and release) and the iOS 27.2 simulator: a passing case and a deliberate breaking provider change.
- **PR B (separable, after A):** publishing to a stub broker in CI, and a real Pact Broker run driven by a script on the owner's Mac. CI automation of the real broker is an open question for the owner (section 9).
- **Not here:** https providers (section 10 gives the follow-up plan), Linux (section 9.1).

## 1. Decisions in one screen

1. **Where the round trip lives: the client package** (`Tests/ClientPackage`), not the main package. It is the only place that uses PactSwift the way a consumer does: by path as a separate package, public API only, no Swift settings of its own, `--disable-testable-imports`, debug and release. An in-package test target would see `package` symbols and run only with the main package's settings. The main package gets no round-trip target (no duplicate provider code).
2. **The "small real provider" is a new library target `UsersService` in the client package**: an app-shaped HTTP service with its own model, an in-memory store (an actor), a router, `Codable` JSON, 404 and 201 responses and a `Location` header. It knows nothing about Pact. It runs on Network.framework's `NWListener` on `127.0.0.1`, port 0 (the OS picks), in the test process, so it works on the iOS simulator, where a test cannot start another process. No third-party dependency: SwiftNIO or Vapor would add a large dependency tree to a package whose point is to show what a client needs, and Vapor does not run on iOS. It is written fresh as app code, not copied from `StubServer` (which stays test support for the main package).
3. **The provider-state endpoint is test glue, not part of the service.** The round-trip test wraps the service's handler: `POST /_pact/provider-states` goes to a state handler that resets and seeds the store; everything else goes to `UsersService`. This is how a real provider's verification test is usually set up.
4. **`UsersService` is a library product of the client package.** PR B's broker package depends on it, and it matches how an app would split modules. With two products, Xcode names the test scheme `UserClient-Package` (PR 9 spike S9-L found the product scheme of a two-product package has no test action), so commit 1 moves the existing device step to that scheme. Spike S1 confirms the scheme names first.
5. **Ordering between writing and verifying is inside each test.** Each round-trip test makes its own temporary directory, runs the consumer side with `Pact.run` (which writes the pact file before it returns), and then verifies `.directories([directory.path])`. Swift Testing runs tests in parallel and has no ordering between tests, and `swift test` (one process for every target) and `xcodebuild` (one process per test target) disagree on process layout, so a handoff from a consumer target to a provider target through a shared folder would be order-dependent and flaky. The test still exercises the real handoff: consumer API writes `<consumer>-<provider>.json` into a folder, the verifier reads the folder. The temporary directory is safe on the simulator here because the file is read in the same test (the `Pact` DocC warning is about the file surviving to the next run).
6. **The deliberate mismatch is a provider release, not a hand-edited response.** `UsersService` takes a `Release` value. `.v1` is the contract the client was written against. `.v2` renames the `name` key to `fullName`, the kind of refactor that breaks consumers. The mismatch test verifies the same consumer-written pact against `.v2` and expects `VerificationError.verificationFailed` with a message that names the consumer, the interactions, their provider states and the missing key, while the interaction that does not touch `name` still passes.
7. **CI:** the client package's tests also run on the iOS 27.2 simulator, in a new step after the main package's simulator steps, gated by `Scripts/simulator-test-report --expect-target` for the client's three test targets. The macOS client step needs no change (it already runs every test target in debug and release).
8. **Broker recommendation (PR B):** a real `pactfoundation/pact-broker` container, pinned by digest, started by a new `Scripts/broker-check` on the owner's Mac and exercised by a separate package `Tests/BrokerCheck`; plus a stub-broker publishing test in `PactSwiftVerifierTests` so that publishing is checked on every CI run, macOS and simulator. Automating the real broker in CI depends on the owner's infrastructure (section 9, open questions 4 and 5).

## 2. Fixed rules (carry into every commit)

- Swift tools 6.4, Xcode 27.2 only, Swift 6 language mode, iOS 17 / macOS 14 floor, arm64 only. Warnings are errors. In the main package every target uses the shared `swiftSettings` (`.strictMemorySafety()` and the six upcoming features; `Scripts/check-upcoming-features` enforces it). The client package keeps setting no Swift settings (H1 decision: it shows a client needs none); CI adds `-warnings-as-errors` and `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`.
- `unsafe` code only in `Sources/PactFFI`. `Scripts/check-unsafe` scans every Swift file in the repository, the client package and `Tests/BrokerCheck` included, for the word `unsafe`, `Unsafe…Pointer` and `@unchecked`, in code, comments and strings. Never write them anywhere else.
- No `DispatchSemaphore`, no `.sync`, no `assumeIsolated`, no `nonisolated(unsafe)`, no locks (`NSLock`, `Mutex`, `os_unfair_lock`). Shared mutable state goes in actors. `NWListener`/`NWConnection` callbacks run on the `DispatchQueue` Network requires; hop into `Task { }` from there, as `StubServer` does.
- Swift Testing only. No XCTest, no `@testable import`. Never skip, disable, `.enabled(if:)` or `withKnownIssue` a test, and never weaken an assertion to get green. A test that needs infrastructure lives in a package that only its script runs (PR B), so no test is ever conditionally off. If a test fails in a way this brief or the spike record does not predict, stop and report to the coordinator with the output.
- No Objective-C, no `Any` (`any Error` is fine), no `JSONSerialization`: encode and decode with `Codable`.
- Commits: semantic titles (`type: Capitalised summary`), each commit builds and passes on its own, rebase-only merges. Review and CI fixes are `fixup! <planned title>` commits, squashed before merge with nmcc24's approval. Never force-push without nmcc24's approval at that time.
- Every commit message ends with exactly this trailer and nothing after it: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. No real names (name a person only as `nmcc24`), no Claude or session links, no reference to plans, reviews, briefs or project files in code, comments, commit messages or PR bodies. If tooling appends an attribution footer to the PR body, remove it and tell the coordinator.
- Pin everything: Docker images by digest, actions by commit (`Scripts/check-action-pins`). New bash scripts start with `#!/usr/bin/env bash` and pass `shellcheck -S style` (the lint job runs it on every such file under `Scripts/`) and run under macOS bash 3.2.

## 3. Step 0: base, branch, PR

- **Base.** nmcc24's priority is to merge #45 first. Do not open PR A until #45 has merged into `main` (`gh api repos/nmcc24/PactSwift/pulls/45 --jq .merged` prints `true`). The spikes (section 4) can run now on `8a635ec`.
- **E2 (#48) and the consumer API.** E2 changes the consumer API the tests use: `Pact(consumer:provider:directory:transport:)` without `writer:` (the `PactFileWriter`/`WriteMode` public API goes away), and `run(_:body:)` without `isolation:`; trailing-closure calls look the same. Write the tests against whatever `main` has when you branch: check `grep -n "public init" Sources/PactSwift/Pact.swift`. On `8a635ec` it is still `Pact(consumer:provider:writer: PactFileWriter(mode: .merge), directory:)`. E2's coordination note also has #45 add `.product(name: "PactSwiftVerifier", package: "PactSwift")` to `UserClientTests` and a `PublicEnumSwitches.swift` import on its rebase: if that is on `main`, keep it; if not, commit 3 adds the product to the new target only.
- **PR A.** Branch `test/verifier-round-trip`. Title `test: Verify a consumer's pact with the provider verifier`. Draft after commit 1 is pushed; ready only when CI is green and section 8 has passed on the Mac. Do not merge: a review comes first.
- **PR B.** Branch `test/broker-check`, from `main` after PR A merges (it needs `UsersService`). Title `test: Publish verification results to a Pact Broker`.
- **PR body:** mirror `.github/PULL_REQUEST_TEMPLATE.md`. Items of Note must state: why the round trip lives in the client package; the scheme rename to `UserClient-Package`; the new simulator step and its measured minutes (and the job timeout change if any, open question 2); the exact failure message the mismatch test pins (paste it); the spike summary table (paste it; name the record only as "the spike record", never by path).

## 4. Spikes to run first (orchestrator, on the Mac, before the executor starts)

Owner rule: spikes early. All in a scratch copy, never pushed. Write the results to the spike record (a project file the orchestrator names) with raw output for every line marked "record". The executor reads that record; where this brief says "from S2", the exact string comes from there.

| # | Question | How | Record |
|---|---|---|---|
| S1 | Client package shape: does a second library product (`UsersService`) plus a test target that depends on both `PactSwift` and `PactSwiftVerifier` build and link in debug and release, on macOS, the simulator and a device, and what are the scheme names? What does a client-package simulator run cost? | In a scratch copy of `Tests/ClientPackage`, add an empty `UsersService` target and product and a test target with one `@Test` that calls `ProviderVerifier()` and `Pact(...)`. Run `xcodebuild -list`; `swift test` in debug and release with `--disable-testable-imports -Xswiftc -warnings-as-errors`; `xcodebuild build-for-testing` then `test-without-building` on an iOS simulator with each scheme `-list` shows; `build-for-testing -destination generic/platform=iOS -configuration Release CODE_SIGNING_ALLOWED=NO`. Time each, cold (fresh `-derivedDataPath`) and warm. | Scheme list; which scheme has the test action with all test targets; any duplicate-symbol or linker warning; cold and warm minutes for the simulator build and run. |
| S2 | Round trip against the core 0.5.13: what does the verifier send and report? | Scratch test: the four interactions of section 6.3 written by `Pact.run` into a temporary directory, then verified against a scratch `NWListener` provider that logs every request and answers per `.v1`, then per `.v2`, then with the `GET /users/{id}` status changed to 500. macOS and simulator. | The pact file as written (full JSON); every state-change request body; whether the state-change response `{"id": 42}` makes the core request `/users/42` (the `fromProviderState` path); the full `VerificationError.description` for `.v2` and for the 500 case; every `InteractionResult.mismatches` line. |
| S3 | `fromProviderState` with a state-change URL: is the response body used for injected values, and what happens when it lacks the key? | Part of S2: also run with the state handler answering `{}`. | Requested path, and the result (expected: falls back to the example `/users/1`, which the store does not hold, so 404 and a failure). |
| B0 | Can the owner's Mac run a Linux container (Docker Desktop, OrbStack, colima, or Apple's `container` tool)? Can the VM runner? | Owner: `docker version` or `container --version`. VM: confirm from the Tart image that `sysctl -n kern.hv_support` is 0 (an Apple silicon macOS guest has no nested virtualisation, so no Docker inside the VM). | Tool and version, or "none". |
| B1 | A real broker: pinned image, sqlite, basic auth, and the HAL shapes the core walks. Only if B0 found a runtime. | `docker pull pactfoundation/pact-broker:<latest 2.x tag>`, record `docker inspect --format '{{index .RepoDigests 0}}'`. Run with `PACT_BROKER_DATABASE_URL=sqlite:////tmp/pact_broker.sqlite3`, `PACT_BROKER_BASIC_AUTH_USERNAME`/`PASSWORD`, `PACT_BROKER_PUBLIC_HEARTBEAT=true`, `PACT_BROKER_BASE_URL=http://127.0.0.1:9292`, `-p 127.0.0.1:9292:9292`. Publish S2's pact with `curl -X PUT .../pacts/provider/<p>/consumer/<c>/version/<v>`, tag it, run a scratch verification with `.broker(PactBroker(..., consumerTags: [VersionSelector(tag:, consumer:)], publishResults: ...))`, then GET the matrix and the latest verification result. | Image tag and digest; start-up seconds; the raw JSON of `GET /`, of the pact the core fetched (its `_links`, especially `pb:publish-verification-results`), the verification result the core POSTed (headers and body as the broker stores it), and the matrix row. Whether the sqlite URL form is right (adjust and record if not). |
| B2 | From the iOS simulator, is the host's `127.0.0.1:9292` reachable? | One `URLSession` GET of `/diagnostic/status/heartbeat` from a scratch simulator test. | Status. |

If S1 shows a duplicate-symbol error from linking both products, stop: that is a product bug for #45's follow-up, not something to work around in tests.

## 5. Package layout (PR A)

`Tests/ClientPackage/Package.swift` after PR A (names fixed; adapt only the `PactSwift` dependency line if E2 changed it):

```swift
products: [
  .library(name: "UserClient", targets: ["UserClient"]),
  .library(name: "UsersService", targets: ["UsersService"]),
],
dependencies: [.package(name: "PactSwift", path: "../..")],
targets: [
  .target(name: "UserClient"),
  .target(name: "UsersService"),
  .testTarget(name: "UserClientTests", dependencies: ["UserClient", .product(name: "PactSwift", package: "PactSwift")]),
  .testTarget(name: "UsersServiceTests", dependencies: ["UsersService"]),
  .testTarget(
    name: "UsersRoundTripTests",
    dependencies: [
      "UserClient", "UsersService",
      .product(name: "PactSwift", package: "PactSwift"),
      .product(name: "PactSwiftVerifier", package: "PactSwift"),
    ]),
],
```

Keep the header comment and extend it in one sentence: the package is now a consumer (`UserClient`) and the provider it talks to (`UsersService`), and `UsersRoundTripTests` checks one against the other through a pact file. If E2 added `PactSwiftVerifier` to `UserClientTests` or a `CompileFailures` folder, keep them.

### 5.1 Files

PR A:

- `Tests/ClientPackage/Package.swift` (commits 1 and 3)
- `Tests/ClientPackage/Sources/UsersService/HTTPServer.swift` (new, commit 1)
- `Tests/ClientPackage/Sources/UsersService/UsersService.swift` (new, commit 1)
- `Tests/ClientPackage/Sources/UsersService/UsersStore.swift` (new, commit 1)
- `Tests/ClientPackage/Tests/UsersServiceTests/UsersServiceTests.swift` (new, commit 1)
- `Tests/ClientPackage/Sources/UserClient/UsersAPI.swift` (commit 3: `users()`, `createUser(name:)`, a typed 404)
- `Tests/ClientPackage/Tests/UsersRoundTripTests/UsersContract.swift` (new, commit 3: the consumer side)
- `Tests/ClientPackage/Tests/UsersRoundTripTests/ProviderHarness.swift` (new, commit 3: state handler, request log, verifier options)
- `Tests/ClientPackage/Tests/UsersRoundTripTests/PactFile.swift` (new, commit 3: `Codable` view of the written pact)
- `Tests/ClientPackage/Tests/UsersRoundTripTests/RoundTripTests.swift` (new, commit 3)
- `Tests/ClientPackage/Tests/UsersRoundTripTests/BreakingChangeTests.swift` (new, commit 4)
- `.github/workflows/build.yml` (commit 1: device step scheme; commit 2: simulator step; commit 3: one more `--expect-target`)

PR B: section 9.4.

## 6. Design details (PR A)

### 6.1 `HTTPServer` (UsersService)

A minimal HTTP/1.1 server, public, because the service is an app module:

- `public struct HTTPRequest: Sendable { method: String; path: String; query: [String: String]; headers: [String: String] (lower-case names); body: Data }`. Split the request target at the first `?`; percent-decode query values with `removingPercentEncoding`.
- `public struct HTTPResponse: Sendable { status: Int; headers: [String: String]; body: Data }` with `static func json(_ status: Int, _ value: some Encodable, headers: [String: String] = [:]) -> HTTPResponse` (JSONEncoder with `.sortedKeys`, `Content-Type: application/json`), and an empty-body initialiser.
- `public final class HTTPServer: Sendable` with `public static func start(_ handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse) async throws -> HTTPServer`, `public let port: UInt16`, `public var baseURL: URL` (`http://127.0.0.1:<port>`), `public func stop()`. Listen on `127.0.0.1` only (`requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)`), wait for `.ready` through an `AsyncStream` of states, throw on `.failed`.
- Per connection: read until the end of headers, then `Content-Length` bytes; a request without `Content-Length` has no body (the core's client sends it for every body; no chunked support, and a `Transfer-Encoding: chunked` request gets `411`). Answer with `Content-Length` and `Connection: close`, then cancel the connection. Malformed request line: `400`. A handler is called once per request.
- Cap a request at 1 MiB (`413`), so a bad client cannot grow memory without bound.

The shape is like `StubServer`'s because both sit on the same Network API; write it as service code (doc comments say what it serves, not what a test needs) and do not import or copy test support.

### 6.2 `UsersStore` and `UsersService`

- `public struct User: Codable, Sendable, Equatable { id: Int; name: String; email: String }`. The provider returns `email` even though the client never reads it: an extra field must not fail verification, and the round trip proves that.
- `public actor UsersStore`: `init(firstID: Int = 42)`; `reset()`; `add(name: String, email: String) -> User` (ids increase from `firstID`); `user(id:) -> User?`; `all() -> [User]` (sorted by id). Ids start at 42 on purpose: the consumer's examples use 1, so a test passes only if the matchers, not the examples, are compared, and only if the state handler's id reaches the request path (mutations MR4 and MR6).
- `public struct UsersService: Sendable` with `public enum Release: Sendable { case v1, v2 }`, `public init(store: UsersStore, release: Release = .v1)` and `public func handle(_ request: HTTPRequest) async -> HTTPResponse`:
  - `GET /users` → `200`, array of users.
  - `GET /users/{id}` → `200` user; `404` `{"error": "user <id> not found"}`; a non-integer id → `400` `{"error": "..."}`.
  - `POST /users` with JSON `{"name": String}` (and `Content-Type` containing `application/json`, else `415`) → `201`, the new user (email `<lowercased name>@example.com`), header `Location: /users/<id>`; undecodable body → `400`.
  - Anything else → `404` `{"error": "no route"}`; a known path with another method → `405`.
  - `.v2` encodes users with the key `fullName` in place of `name` (a separate `Encodable` view, or `CodingKeys` chosen by release). Everything else is the same, so exactly the interactions that read `name` break.
- `UsersServiceTests` (commit 1): start the server with `UsersService` over a store, and check with `URLSession` (ephemeral) the five routes above, the `Location` header, a `.v2` user body having `fullName` and no `name`, and that two servers get different ports. Suite `.timeLimit(.minutes(1))`. These are ordinary app tests; they make the provider trustworthy before the pact tests rely on it.

### 6.3 The consumer side (`UsersContract.swift`, `UsersAPI.swift`)

`UsersAPI` gains (public, same style as `user(id:)`): `users() async throws -> [User]`; `createUser(name: String) async throws -> (user: User, location: String)`; and `user(id:)` throws `UsersAPIError.notFound(id:)` on `404` (a `public enum UsersAPIError: Error, Equatable`), keeping `URLError(.badServerResponse)` for other statuses so `UsersAPITests` is unchanged. `UserClient.User` keeps `id` and `name` only.

Consumer `"user-client"`, provider `"users"` (the names `UsersAPITests` uses; different directories, so no conflict). Four interactions, each with a provider state so the verifier always seeds the store first:

1. `"a request for a user"`, `.given("a user exists", ["name": "Mary"])`: `GET` path `.fromProviderState("/users/${id}", example: "/users/1")`; `200`, `Content-Type: application/json`, body `["id": .integerLike(1), "name": .like("Mary")]`. Client call: `user(id: 1)`.
2. `"a request for all users"`, `.given("two users exist")`: `GET /users`; `200`, body `.eachLike(["id": .integerLike(1), "name": .like("Mary")], min: 1)`. Client call: `users()`.
3. `"a request for a missing user"`, `.given("no users exist")`: `GET /users/99`; `404`, body `["error": .like("user 99 not found")]`. Client call: `user(id: 99)` throws `.notFound(id: 99)` (assert with `#expect(throws:)`).
4. `"a request to create a user"`, `.given("no users exist")`: `POST /users`, header `Content-Type: application/json`, body `["name": .like("Ann")]`; `201`, headers `Content-Type: application/json` and `Location: .regex("^/users/[0-9]+$", example: "/users/1")`, body `["id": .integerLike(1), "name": .like("Ann")]`. Client call: `createUser(name: "Ann")`.

Matcher kinds covered: integer, type, regex (header), `eachLike` with `min`, and a provider-state generator; provider states with and without params. Spell the calls exactly as the public API on `main` spells them (check `Sources/PactSwift/Values/Matcher.swift`, `Generator.swift`, and `Interaction.given` overloads); the list above is the intent.

`UsersContract` exposes one function the tests call: `static func writePact(into directory: URL) async throws -> URL`. It runs each interaction in its own `Pact.run` against `UsersAPI(baseURL: server.baseURL)`, asserting what the client returns (as a consumer test does), and returns `directory.appending(path: "user-client-users.json")`. Four `run` calls into one directory also exercise the merge. The `Pact` value is built once per call, with the directory passed in.

### 6.4 The provider harness (`ProviderHarness.swift`)

- `actor RequestLog { private(set) var lines: [String] }` (`"METHOD /path"`).
- `struct StateChange: Decodable { state: String; params: [String: String]?; action: String? }`. Decode `params` values as strings only if S2 shows the core sends strings for `"Mary"`; the shape is fixed by S2.
- `func withProvider<T>(release: UsersService.Release, _ body: (HTTPServer, RequestLog) async throws -> T) async throws -> T`: makes a `UsersStore`, a `UsersService`, and starts one `HTTPServer` whose handler logs the request, sends `POST /_pact/provider-states` to `handleState`, and everything else to the service. Stops the server on every path (`defer`).
- `handleState`: `await store.reset()`; then per state: `"a user exists"` adds one user with `params["name"]` and answers `200` `{"id": <new id>}` (the value the core injects into `${id}`); `"two users exist"` adds two; `"no users exist"` adds none; an unknown state answers `400` `{"error": "unknown state <name>"}` so a renamed state fails loudly. Answers `200` `{}` otherwise.
- `func options(for server: HTTPServer, directory: URL) -> ProviderVerifier.Options`: `provider: .init(name: "users", url: server.baseURL, port: Int(server.port))`, `pactsSource: .directories([directory.path])`, `stateChangeURL: server.baseURL.appending(path: "_pact/provider-states")`, `requestTimeout: .seconds(5)`.
- A `withTemporaryDirectory` helper as in `UsersAPITests` (unique name, removed on exit).

### 6.5 Tests

`@Suite(.timeLimit(.minutes(2)))` on both suites (the client step runs release builds on a busy VM).

**`RoundTripTests`** (commit 3):

- `consumerPactVerifiesAgainstTheService`: in a fresh directory, `writePact(into:)`; then, inside `withProvider(release: .v1)`, `try await ProviderVerifier().verify(options: options(...))`. Expect: `report.passed`; `report.interactions.count == 4`; every interaction passed, with `consumer == "user-client"`; the set of descriptions equals the four above; `providerStates` of `"a request for a user"` is `["a user exists"]`. The request log contains `GET /users/42` (proves the state handler's id reached the path) and exactly four `POST /_pact/provider-states`, and every non-state request in the log is one of the four interactions' requests (order as S2 recorded, or compare as a multiset if S2 shows the core's order is not stable).
- `pactFileComesFromTheConsumer`: after `writePact`, decode the file with `PactFile` (a `Decodable` view: consumer and provider names, interactions with description, `providerStates` with params, request `generators`, response `matchingRules`, and `metadata.pactSpecification.version`). Expect: names `user-client` and `users`; four interactions; specification `3.0.0` (what PactSwift writes today; take the exact value from S2); a `ProviderState` generator on the path of `"a request for a user"`; an `integer` rule at `$.id` and a `type` rule at `$.name` for that response; a `regex` rule on the `Location` header of the create interaction; the state params `name` = `Mary`. This proves the verified pact is PactSwift's output with real matchers, not a fixture.
- `verifyingBeforeTheConsumerWroteFails`: verify an empty fresh directory against the service: `.verificationFailed` whose first line is the zero-interaction line of PR 9 (`provider verification failed: the Pact core verified no interaction`), and the provider log is empty. This pins the ordering contract: the verifier reads only what the consumer has already written.

**`BreakingChangeTests`** (commit 4):

- `renamedFieldFailsWithAUsefulMessage`: same consumer pact, `withProvider(release: .v2)`. `do throws(ProviderVerifier.VerificationError)`, then `guard case .verificationFailed(let report)`; any other case or no throw is an `Issue.record` with the value. Expect: not passed; four interactions; exactly `"a request for a user"`, `"a request for all users"` and `"a request to create a user"` failed, and `"a request for a missing user"` passed; each failed interaction has a non-empty `mismatches` that mentions `name` (exact fragment from S2, e.g. the core's missing-key line). On `error.description`: the first line is `provider verification failed: 3 of 4 interactions failed`; it contains `- user-client: a request for a user (given a user exists): ` followed by S2's mismatch text; it contains `Verifier output:`. Pin the full first two lines exactly as S2 recorded; for the rest assert fragments so a core upgrade that rewords output text fails with a clear diff, not silently.
- `wrongStatusFailsWithTheStatus`: the store is left empty for one interaction by a harness variant whose `"a user exists"` handler adds nobody, so `GET /users/<id>` answers `404`: the failure names `"a request for a user"` and its status mismatch line (S2 records the text, for example `expected 200 but was 404`). This covers a status mismatch from a real provider rather than a stub. If S3 shows the injected id is missing when nobody was added, the request goes to the example path `/users/1`, which still answers `404`; either way, assert on the S2/S3 record.

All tests build their own directory, store and server, so they run in parallel safely.

## 7. CI (`.github/workflows/build.yml`)

- **Commit 1.** In `"📲 Build the client package for an iOS device"`, change `-scheme UserClient` to the scheme S1 found holds the test action for every test target (expected `UserClient-Package`). Without this the device step builds no tests once a second product exists.
- **Commit 2.** New step after the device build step and before `"🔎 Compare the pact files with the 1.x golden files"` (those two stay last):

  ```yaml
  - name: "🧪 Test the client package on the iOS simulator"
    timeout-minutes: 15
    working-directory: Tests/ClientPackage
    env:
      UDID: ${{ steps.simulator.outputs.udid }}
    run: |
      set -o pipefail
      bundle="$RUNNER_TEMP/client-simulator-tests.xcresult"
      rm -rf "$bundle" "$RUNNER_TEMP/client-simulator-diagnostics" "$RUNNER_TEMP/client-summary.json"
      xcodebuild build-for-testing -scheme UserClient-Package -destination "id=$UDID" \
        SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
      launched_at="$(date -u +%s)"
      status=0
      xcodebuild test-without-building -scheme UserClient-Package -destination "id=$UDID" -resultBundlePath "$bundle" \
        SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet 2>&1 \
        | tee "$RUNNER_TEMP/client-xcodebuild-test.log" || status=$?
      # then xcresulttool summary and diagnostics export, and Scripts/simulator-test-report exactly as the main
      # simulator step does (paths relative to the repository root: ../../Scripts/...), with
      # --expect-target UserClientTests --expect-target UsersServiceTests
  ```

  Mirror the main step's xcresulttool and report lines; do not invent new flags. Add an upload of the bundle on failure (`client-simulator-tests-xcresult`, same pinned action and retention as the existing upload). Measure the step's minutes on the VM run and the hosted run and put them in the PR body. Job budget: the PR 28 note says the worst hang path was about 40 of 45 minutes before H1's and PR 9's additions; with S1's numbers, raise `timeout-minutes` of the job (open question 2, default 55) in this commit and say why in a comment next to it.
- **Commit 3.** Add `--expect-target UsersRoundTripTests` to the new step.
- The macOS client step (`swift test --package-path Tests/ClientPackage -c debug|release --disable-testable-imports -Xswiftc -warnings-as-errors`) already runs every test target and greps the Swift Testing summary: no change, but confirm in its log that `RoundTripTests` and `BreakingChangeTests` ran in both configurations.

## 8. Mac verification (orchestrator, Xcode 27.2)

Use the iOS 27.2 runtime if installed; otherwise iOS 27.1 built with the 27.2 SDK, recorded as in PR 9 section 18. Do not download a runtime without nmcc24's go-ahead.

Step 1, at the head of PR A:

```bash
set -euo pipefail
cd <clone> && git fetch && git checkout test/verifier-round-trip && git clean -fdx -e build
sudo xcode-select -s /Applications/Xcode_27.2.app && xcodebuild -version
Scripts/check-upcoming-features && Scripts/check-unsafe && Scripts/check-compile-failures
swift build --build-tests 2>&1 | tee build.log
if grep -n 'warning:' build.log; then echo "FAIL: warnings"; exit 1; fi
for c in debug release; do
  swift test --package-path Tests/ClientPackage -c "$c" --disable-testable-imports -Xswiftc -warnings-as-errors 2>&1 | tee "client-$c.log"
  grep -Eq 'Test run with [1-9][0-9]* tests? .*passed' "client-$c.log" || { echo "FAIL: no passing run ($c)"; exit 1; }
  if grep -E 'Test run with .*failed' "client-$c.log"; then echo "FAIL: failed tests ($c)"; exit 1; fi
  grep -E 'Suite "?(RoundTripTests|BreakingChangeTests|UsersServiceTests)' "client-$c.log" | head
done
(cd Tests/ClientPackage && xcodebuild -list)
if xcrun simctl list runtimes | grep -q '^iOS 27\.2 '; then RUNTIME='iOS 27.2'; else RUNTIME='iOS 27.1'; fi
UDID="$(Scripts/ci-simulator "$RUNTIME")"; xcrun simctl boot "$UDID" || true; xcrun simctl bootstatus "$UDID" -b
cd Tests/ClientPackage
time xcodebuild build-for-testing -scheme UserClient-Package -destination "id=$UDID" SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
rm -rf /tmp/rt.xcresult /tmp/rt-diag; set +o pipefail
xcodebuild test-without-building -scheme UserClient-Package -destination "id=$UDID" -resultBundlePath /tmp/rt.xcresult \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet 2>&1 | tee /tmp/rt-sim.log; STATUS=${PIPESTATUS[0]}; set -o pipefail
xcrun xcresulttool get test-results summary --path /tmp/rt.xcresult --format json > /tmp/rt-summary.json
xcrun xcresulttool export diagnostics --path /tmp/rt.xcresult --output-path /tmp/rt-diag
python3 -I ../../Scripts/simulator-test-report --status "$STATUS" --bundle /tmp/rt.xcresult --summary /tmp/rt-summary.json \
  --log /tmp/rt-sim.log --diagnostics /tmp/rt-diag \
  --expect-target UserClientTests --expect-target UsersServiceTests --expect-target UsersRoundTripTests
xcodebuild build-for-testing -scheme UserClient-Package -configuration Release -destination generic/platform=iOS \
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
```

Also run the main package's simulator steps once (PR 9 section 18 step 1) to show nothing there changed.

Step 2, every commit on its own: `git rebase --exec '<the macOS lines of step 1>' origin/main` on a local copy (never pushed); commit 2 onward also gets the simulator lines.

Step 3, flakiness: 20 macOS runs of `swift test --package-path Tests/ClientPackage --filter 'RoundTripTests|BreakingChangeTests'` and 5 simulator runs with `-only-testing:UsersRoundTripTests`. All must pass. Record the slowest.

Step 4, mutations. Each on a throwaway local commit, never pushed; each must give exactly the stated result on macOS (debug), then revert:

| # | Mutation | Expected |
|---|---|---|
| MR1 | `UsersService` `.v1` encodes `fullName` (break the provider) | `consumerPactVerifiesAgainstTheService` red; `renamedFieldFailsWithAUsefulMessage` still green (it expects the failure) |
| MR2 | `writePact` returns without calling `Pact.run` (remove the consumer write) | `consumerPactVerifiesAgainstTheService` red with the zero-interaction line; `pactFileComesFromTheConsumer` red |
| MR3 | In the round-trip test, verify before `writePact` | red, zero-interaction line |
| MR4 | State handler answers `{}` for `"a user exists"` | `consumerPactVerifiesAgainstTheService` red: the core requests `/users/1` (S3), which the store does not hold |
| MR5 | State handler ignores params and adds nobody for `"a user exists"` | red, naming `a request for a user` and a `404` |
| MR6 | Consumer: `"id": .integerLike(1)` becomes `"id": .equalTo(1)` (spell per `main`) | `consumerPactVerifiesAgainstTheService` red: the store's id is 42 |
| MR7 | `BreakingChangeTests` uses `.v1` | `renamedFieldFailsWithAUsefulMessage` red (no throw) |
| MR8 | Harness `options` gives provider name `"user"` | red, zero-interaction line (directory source filters by provider) |
| MR9 | `UsersService` drops `email` from users | everything stays green (extra fields are allowed: proves the pact does not over-specify) |
| MR10 | In `build.yml`, drop `UsersRoundTripTests` from the scheme run (use `-skip-testing:UsersRoundTripTests` in the simulator lines) | `simulator-test-report` fails naming `UsersRoundTripTests` |
| MR11 | Client package simulator step uses `-scheme UserClient` | the step fails or the report names missing targets (record which) |

Record every result in the PR's verification comment.

## 9. The Pact Broker (PR B)

### 9.1 Is there a Linux path? No.

The verifier needs the Pact core, shipped as `PactFFI.xcframework` with macOS and iOS slices only (`macos-arm64`, `ios-arm64`, `ios-arm64-simulator`). `PactFFI` links SystemConfiguration, Security and IOKit/UIKit, and 2.0 dropped Linux support. A Linux path would mean a Linux `libpact_ffi` build, a conditional binary target in `Package.swift`, and porting `PactFFI` off Apple frameworks: a platform project, not a test. The provider in this brief also uses Network.framework. So `PactSwiftVerifier` cannot run on the hosted ubuntu jobs. An ubuntu job with a broker service container could only check that the broker accepts a pact PactSwift wrote, which says nothing about the verifier: not worth a job.

### 9.2 Options for a real broker

The verifier must run on macOS (or the simulator) and reach the broker.

| Option | What | Cost | Coverage | Depends on |
|---|---|---|---|---|
| R1. Owner's Mac, script | `Scripts/broker-check` starts a pinned `pactfoundation/pact-broker` container (sqlite, basic auth) on `127.0.0.1:9292`, runs `Tests/BrokerCheck` against it, stops it. Run by the orchestrator in Mac verification and in the release checklist. | Small: one script, one small package. No CI change, no secret. | Real broker, real HAL, tag selectors, basic auth, publishing, matrix. macOS; the simulator too if B2 passes. Not on every CI run. | A container runtime on the Mac (B0). |
| R2. Broker on the Mac host, reached from the VM runner | The same container left running on the host (restart policy), the VM job reaches it through the Tart NAT gateway (typically `192.168.64.1`). A CI step runs the broker check on `self-hosted` only. | Small in the repo; owner keeps a service running and opens a host port to the VM network. Unique pacticipant names per run (the broker persists). | As R1, on every trusted CI run. Skipped on the hosted fallback and fork PRs (an infra-conditional step, not a skipped test). | R1, plus the owner accepting a host service reachable from VMs (D8 posture). |
| R3. Docker inside the macOS job | Service container on the macOS runner. | None if it worked. | | Not feasible: hosted Apple silicon runners have no Docker, and a macOS guest on Apple silicon has no nested virtualisation, so the Tart VM cannot run a Linux VM (B0 confirms). |
| R4. Broker as a Ruby app in the macOS job | `bundle install` of the `pact_broker` gem with a checked-in `Gemfile.lock` and sqlite, run with `rackup` in the job. | Medium: Ruby setup, native gem builds, about 3 to 8 minutes a run, a large gem tree executed on the owner's VM. | As R1, on every run, both runner kinds. | A Ruby toolchain in the VM image and the hosted image; supply-chain review of the gem tree. |
| R5. Hosted broker (PactFlow free plan) | Tests publish and verify against a PactFlow account with a token secret. | Small in the repo; an account, a secret, an external service. | Real SaaS broker and token auth, every trusted run on both runner kinds. Forks have no secret (step conditional). | Owner account; free-plan limits; data and availability outside the repo. |
| R6. Stub broker with publishing | Extend the main package's stub broker so the pact it serves carries a `pb:publish-verification-results` link, and record the POSTed result. | Small. Every CI run, macOS and simulator, forks included. | What the core sends when publishing (version, branch, build URL, success), not a real broker. | Nothing. |

**Recommendation:** R1 plus R6 in PR B. R6 makes "publishing results never sent anywhere" false on every CI run at almost no cost; R1 gives real-broker evidence now without touching CI or the owner's network. For CI automation of the real broker, R2 is the cheapest if nmcc24 already runs a container tool on the Mac and accepts a host port reachable from the VM; otherwise R5 if he wants a hosted service, and R4 only if neither. That choice depends on his infrastructure: open questions 4 and 5. PR B does not add a CI step for R1 until he answers.

### 9.3 PR B design

- **Commit 5, `test: Check the verification results the verifier publishes`** (main package, `Tests/PactSwiftVerifierTests`): add to `Support/Pacts.swift` a `Pacts.publishingBroker(pact:)` handler: `GET /` and the for-verification GET as today; the for-verification POST returns one embedded pact whose `self` href points back at the stub; `GET` of that href returns the pact with `_links` holding `pb:publish-verification-results` (exact shape copied from B1's record, or from the core's source if B1 could not run); `POST` there answers `201 {}`. New test `publishesTheVerificationResult` in `BrokerRequestTests.swift`: verify with `publishResults: .init(providerVersion: "1.2.3", providerBranch: "main", buildURL: URL(string: "https://ci.example/run/1"))`, then decode the POST body (`Decodable`, keys from B1: expected `success`, `providerApplicationVersion`, `buildUrl`, `testResults`) and check success `true`, the version and the build URL; check the branch where the core sends it (B1 says whether by body or by a separate `PUT` on the branch version resource: assert the request the core makes). A second test with a failing provider checks `success == false`. These run under the existing scheme on the simulator too.
- **Commit 6, `test: Verify against a real Pact Broker`:**
  - `Tests/BrokerCheck/Package.swift`: a separate package, platforms as the client package, dependencies `PactSwift` (path `../..`) and `UserClient` (path `../ClientPackage`, products `UserClient` and `UsersService`), one test target `BrokerCheckTests` depending on `PactSwift`, `PactSwiftVerifier`, `UserClient`, `UsersService`. Not built by CI's other steps; only the script runs it, so its tests may require the broker without any test being conditionally off.
  - `Tests/BrokerCheck/Tests/BrokerCheckTests/BrokerRoundTripTests.swift`: reads `PACT_BROKER_BASE_URL`, `PACT_BROKER_USERNAME`, `PACT_BROKER_PASSWORD` (a missing variable is a failing `#require` that says to run `Scripts/broker-check`). Unique names per run: consumer `user-client-<8 hex>`, provider `users-<8 hex>`, consumer version and tag `rt-<8 hex>`. Steps: (1) consumer: one or two of section 6.3's interactions (with the unique names) written with `Pact.run`; (2) publish with `URLSession`: `PUT /pacts/provider/<p>/consumer/<c>/version/<v>` with the file as body, then `PUT /pacticipants/<c>/versions/<v>/tags/<tag>`; (3) verify with `.broker(PactBroker(url:, auth: .auth(.init(username:password:)), providerName: <p>, consumerTags: [VersionSelector(tag: <tag>, consumer: <c>)], publishResults: .init(providerVersion: "pv-1", providerBranch: "main", buildURL: ...)))` against `UsersService` `.v1` with the same state handler as PR A (copy the small harness; packages cannot share test files); expect a passing report; (4) `GET` the matrix for `<c>@<v>` and `<p>@pv-1` and assert one row with `verificationResult.success == true`; (5) verify again as `pv-2` against `.v2`, expect `.verificationFailed`, and assert the matrix row for `pv-2` has `success == false`. JSON views as `Decodable` structs with only the keys used (from B1).
  - Publishing uses `URLSession` from the test, not `curl` in the script: the consumer step, the publish and the verification stay in one Swift flow with one failure report, and the same test can run on the simulator if B2 passes. `curl` stays in the script for the heartbeat only.
  - `Scripts/broker-check` (bash 3.2, shellcheck clean): picks `docker` or `container` (whichever B0 found; fail with a message if none), pulls the image by digest (`pactfoundation/pact-broker:<tag>@sha256:<digest>`, a constant at the top), runs it detached on `127.0.0.1:9292` with a random container name, random basic-auth password and sqlite, waits for `GET /diagnostic/status/heartbeat` (60 s), runs `swift test --package-path Tests/BrokerCheck --disable-testable-imports -Xswiftc -warnings-as-errors` with the variables, greps the Swift Testing summary as CI does, and removes the container on every exit (`trap`). Optional `--simulator <udid>` runs the same tests with `xcodebuild test` and `TEST_RUNNER_PACT_BROKER_*`. Header comment says what it needs and that CI does not run it.
  - `Scripts/broker-check` is a bash file under `Scripts/`, so the lint job's shellcheck covers it with no workflow change.
- If nmcc24 picks R2, a later commit adds a VM-only CI step that runs the same tests with `PACT_BROKER_BASE_URL` pointing at the host; R5 likewise with a token (`.token`). Neither is in PR B unless he answers before it is written.

### 9.4 PR B files

`Tests/PactSwiftVerifierTests/Support/Pacts.swift`, `Tests/PactSwiftVerifierTests/BrokerRequestTests.swift` (commit 5); `Tests/BrokerCheck/Package.swift`, `Tests/BrokerCheck/Tests/BrokerCheckTests/{BrokerRoundTripTests,ProviderHarness,BrokerAPI}.swift`, `Scripts/broker-check` (commit 6).

### 9.5 PR B Mac checks

The main package's section 18 of PR 9 (macOS and simulator) for commit 5; mutations: drop `publishResults` from `plan()` (the publishing tests red), map `success` wrongly in the stub (red). For commit 6: `Scripts/broker-check` green twice in a row (unique names make reruns independent), then with `.v1` swapped for `.v2` in step 3 (red, naming the broken interactions), and with the wrong password (red with a clear 401 message from the core; record it). Record the image digest, the run minutes and the raw matrix row.

## 10. Not in these PRs: https providers

The core's verifier uses rustls with `rustls-platform-verifier` 0.7.1 on every slice (from the xcframework's symbols), so it trusts what the platform trust store trusts, and PactSwift always passes `disable_ssl_verification = 0` (`Options+Plan.swift`). A provider with a self-signed certificate therefore fails today, and no public option changes that. Two routes for a follow-up PR, open question 7:

- H1: a public `disableTLSVerification` option (the core already has the parameter; pact-js and pact-jvm expose the same switch), with tests: a TLS `NWListener` provider with a checked-in test-only certificate fails without the option (message names the certificate) and passes with it, on macOS and the simulator. Additive API, a `feat:`.
- H2: no API change; trust a test CA in CI (`xcrun simctl keychain <udid> add-root-cert`, and `security add-trusted-cert` on macOS, which may need interactive authorisation on the owner's Mac). Proves real trust evaluation but changes machine state.

Recommended: H1, as its own PR after PR B, with a spike for loading the identity in a test without unsafe pointer APIs.

## 11. Commit plan

PR A (`test/verifier-round-trip`, after #45 merges):

1. `test: Add a users service to the client package`: `Package.swift`, `Sources/UsersService/*`, `Tests/UsersServiceTests/*`, `build.yml` (device step scheme).
2. `ci: Run the client package's tests on the iOS simulator`: `build.yml` (new step, upload on failure, job timeout per open question 2).
3. `test: Verify the users client's pact against the users service`: `Package.swift` (new test target), `Sources/UserClient/UsersAPI.swift`, `Tests/UsersRoundTripTests/{UsersContract,ProviderHarness,PactFile,RoundTripTests}.swift`, `build.yml` (`--expect-target UsersRoundTripTests`).
4. `test: Check that a breaking provider change fails verification`: `Tests/UsersRoundTripTests/BreakingChangeTests.swift` (and the harness variant for the status test).

PR B (`test/broker-check`, after PR A merges):

5. `test: Check the verification results the verifier publishes`
6. `test: Verify against a real Pact Broker`

Each commit builds and passes macOS, the client package in debug and release, and (from commit 2) the client simulator run on its own.

## 12. Acceptance criteria

PR A:

1. A pact written by `Pact.run` through `UsersAPI` (four interactions; integer, type, regex and `eachLike` matchers; provider states with and without params; a provider-state generator) verifies against `UsersService` `.v1` through `.directories`, on macOS in debug and release and on the iOS 27.2 simulator in CI.
2. The same pact against `.v2` throws `.verificationFailed`; the message's first line is `provider verification failed: 3 of 4 interactions failed`, it names consumer, interaction, provider state and the `name` mismatch, and the untouched interaction passes.
3. `pactFileComesFromTheConsumer` proves the verified file is PactSwift's output (generator, matching rules, state params).
4. `verifyingBeforeTheConsumerWroteFails` pins the ordering contract.
5. `UsersRoundTripTests` depends on the `PactSwiftVerifier` product from outside the package, with `--disable-testable-imports`, and builds for a device in release.
6. The client simulator step's `--expect-target` lists all three client test targets and passes.
7. `Scripts/check-unsafe`, `Scripts/check-upcoming-features`, `Scripts/check-compile-failures`, `Scripts/check-action-pins` and actionlint pass; `git diff origin/main -- Tests .github | grep '^+' | grep -nE 'DispatchSemaphore|\.sync\(|assumeIsolated|nonisolated\(unsafe\)|NSLock|Mutex|os_unfair_lock|JSONSerialization|@testable|enabled\(if|withKnownIssue|XCTest'` prints nothing.
8. Every mutation of section 8 behaves as stated; CI green on the head; the PR body has the measured step minutes and the pinned failure message.

PR B:

9. The stub-broker publishing tests pass on macOS and the simulator and fail under their mutations.
10. `Scripts/broker-check` passes twice in a row on the owner's Mac against the pinned image; the broker's matrix shows the published success for the good provider version and failure for the broken one.

## 13. Risks

- **#45 and E2 timing.** The consumer API changes with E2 (`writer:` and `isolation:` go). Mitigation: section 3 tells the executor to read `main` at branch time; the shapes in this brief are intent, not spelling.
- **Scheme rename.** Adding the `UsersService` product changes the client's Xcode scheme names; the device step silently building no tests is the failure mode. Mitigation: S1, commit 1 changes the step, MR11.
- **Job time.** The new simulator step adds an estimated 3 to 6 minutes (cold build of PactSwift, the verifier and the client for the simulator) on a job already near its 45-minute limit. Mitigation: S1 measures it; open question 2 raises the limit; the step has its own 15-minute limit; it runs after every existing result-producing step except the two last ones.
- **Linking both products.** Both products link the same static `CPactFFI`. SwiftPM should link it once; S1 checks for duplicate symbols on every platform.
- **Core output text.** The mismatch assertions depend on the core 0.5.13 wording. A core upgrade that rewords will fail these tests; that is intended (the message is the product), and the fix is to update the pinned text with the new wording in the same PR as the core bump.
- **`fromProviderState` behaviour** is from the core's design, confirmed only by S2/S3. If the core does not inject the state-change response, drop the generator from interaction 1 (path `/users/42` would then need the store to start at 1: change `firstID` and MR6's premise) and report; do not weaken other assertions.
- **Parallel tests and ports.** Each test has its own server on port 0 and its own store; nothing is shared. The core's mock servers and the provider both listen on `127.0.0.1`.
- **Proxies.** As in PR 9: a system proxy that does not exempt `127.0.0.1` breaks local verification. Record it if the Mac has one.
- **Real broker drift.** `pactfoundation/pact-broker` is pinned by digest; a later image may change HAL details. Only the script uses it.
- **Selectors.** `VersionSelector` keeps the 1.x tag-only shape. Modern brokers recommend `mainBranch`, `branch` and `deployedOrReleased` selectors, which PactSwift cannot express; the broker check uses tags, which still work. See open question 8.

## 14. Open questions for nmcc24 (the executor proceeds on the defaults)

1. **Where the round trip lives.** Client package only (default), main package only, or both? Default: client package, as the consumer's view; the main package keeps its stub tests.
2. **Job time limit.** Raise the Apple job's `timeout-minutes` from 45 to 55 for the client simulator step (default, adjusted to S1's numbers), or keep 45 and run the client package on the simulator only on pushes to `main`?
3. **`UsersService` as a product** of the client package, and the scheme switch to `UserClient-Package` (default yes; PR B needs the product).
4. **Container runtime on your Mac** (blocks only PR B's commit 6): do you have Docker Desktop, OrbStack, colima or Apple's `container` tool, and may the orchestrator pull `pactfoundation/pact-broker` and run it on `127.0.0.1:9292` during checks? Default: yes if one is installed; otherwise commit 6 waits and PR B ships commit 5 alone.
5. **Real broker in CI.** None for now (default), R2 (a broker on your Mac reachable from the VM runner), R5 (PactFlow free plan with a token secret), or R4 (Ruby broker inside the job)? Recommendation once you want it: R2 if you accept a host service reachable from the VMs, else R5.
6. **PR B as a separate PR** after PR A (default), or as extra commits on PR A?
7. **https providers.** Follow-up `feat:` PR adding a `disableTLSVerification` option with TLS tests (default, H1), CI trust-store setup (H2), or nothing before 2.0?
8. **Branch-based consumer version selectors.** `VersionSelector` supports tags only (the 1.x shape); brokers now recommend branch, main-branch and deployed-or-released selectors. Add them in a later additive `feat:` PR before 2.0 (default), or leave for 2.x?
9. **A cross-process handoff check** (one `swift test` invocation writes pacts to a CI folder, a second one verifies it), closer to how separate consumer and provider pipelines work? Default: no; the in-test handoff covers the same file contract, and `check-parallel-processes` already covers multi-process writes.
