# PR 9 execution brief: provider verification as the `PactSwiftVerifier` product

Revision 1, planned against `origin/main` at `0b2a8b5`. Nothing in this brief has been compiled: the planning container has no Swift toolchain. Every Swift claim is checked by the spikes in section 4 and the Mac list in section 18, which the orchestrator runs on the owner's Mac (Xcode 27.2).

Inputs read for this brief:
- stage-1 plan row 9, section 2 (`ProviderVerifier` sketch), section 5 S5 (verifier spike: Security and IOKit needed on macOS, iOS untested), section 7 (L14 goes to PR 9 and PR 11), and the PR 8 finding that `XCTFail` inside Swift Testing only warns;
- 1.x at tag `v1-final`: `Sources/ProviderVerifier.swift`, `Sources/Model/{PactBroker,ProviderVerifier+Error,ProviderVerifier+Options,ProviderVerifier+Provider,VersionSelector,WIPPacts}.swift`, and the 34 tests in `Tests/Model/{PactBrokerTests,ProviderVerifier+OptionsTests,VersionSelectorTests,WIPPactsTests}.swift` and `Tests/Services/ProviderVerifierTests.swift`;
- the 0.5.13 header `Headers/CPactFFI/pact_ffi.h` (lines 4410 to 4784, every `pactffi_verifier_*` declaration);
- the released `pact-ffi-0.5.13-1` xcframework (downloaded, SHA-256 `d4793905…c4527`, equal to the pinned checksum) for a symbol analysis of the three slices;
- `Sources/PactFFI/*`, `Sources/PactSwift/{Pact,PactError,PactSwift}.swift`, `Package.swift`, `.github/workflows/build.yml`, `Scripts/{check-unsafe,check-compile-failures,simulator-test-report,test-simulator-test-report}`, `Tests/MIGRATION-MAP.md`, `CHANGELOG.md`;
- `plans/core-executor-brief.md` (D2: which core functions take `MANAGER` and `PACT_HANDLES`), `plans/pr8-brief.md`, `plans/pr10-brief.md`, their reviews, `reviews/pr28-fable-review.md` and `reviews/pr29-review.md`;
- open PR #30 (`fix: Clean up the stage-1 follow-ups`), which touches `FFIError.swift` and `Tests/PactSwiftTests/Pact/RunTests.swift`.

## 1. Decisions in one screen

1. **Product and target.** A new library target `PactSwiftVerifier`, depending on `PactFFI` only, exposed as the product `PactSwiftVerifier`. A consumer-only app that depends on the `PactSwift` product never compiles it. Both products link the same `CPactFFI` archive, so the verifier adds no download.
2. **Linking.** No linker settings on the new target. The symbol analysis (section 5) shows the verifier needs exactly the frameworks `PactFFI` already links: IOKit is referenced only from the `sysinfo` crate in the macOS slice, and the two iOS slices reference no IOKit symbol at all, so the existing `.linkedFramework("IOKit", .when(platforms: [.macOS]))` is right. Plan row 9's "the verifier target additionally links Security and IOKit" is already satisfied by `PactFFI` since PR 3 / #14. The iOS simulator run and the generic iOS device build confirm it.
3. **Failure reporting.** `verify(options:)` is `async throws(VerificationError)` and returns a `VerificationReport`. The library imports neither XCTest nor Testing. A thrown error is reported at the test's own `try await` under both runners, the same contract as `Pact.run`. `Issue.record` was rejected: it would make the product link the Testing framework, which an app target cannot link, and the PR 8 finding shows that library-side reporting goes wrong under the other runner.
4. **Threading.** `pactffi_verifier_execute` blocks for the whole verification. It runs in one synchronous method of a `package actor VerifierExecutor` whose executor is a `DispatchSerialQueue` created for that one verification (default QoS). The compiler enforces that the blocking call never runs on the cooperative pool (it is actor-isolated) and never on `PactCoreActor`'s queue (it is a different actor). Parallel verifications get parallel queues. The core-executor survey found that only `mock_server/mod.rs` and `mock_server/handles.rs` take `MANAGER` or `PACT_HANDLES`, so a verification should not hold up mock servers; spike S9-G and a permanent test check that.
5. **Cancellation and time limits.** The core has no cancel call. A task cancelled before the run starts throws `.cancelled`. A run in progress always finishes; the per-request timeout (`requestTimeout`, default 5 s, the 1.x command-line default) bounds each provider request. The test framework's time limit fails the test but cannot stop the core.
6. **Options keep their 1.x shape.** The same type names and nesting (`ProviderVerifier.Options`, `.Provider`, `.VerificationError`, `PactsSource`, `FilterPacts`, `PactBroker`, `VersionSelector`, `WIPPacts`). The renames and removals are listed in section 15.3 for PR 11.
7. **"Options encode the same as 1.x" (and L14).** `Options` is turned into a `VerifierPlan`, an ordered list of `VerifierCall` values in `PactFFI`. Each case is one `pactffi_verifier_*` function and carries exactly its arguments. The executor applies the list with one `switch` that makes one FFI call per case and nothing else. The 1.x tests asserted the command-line argument string; their ports assert the `VerifierCall` values, without the core. Section 9 is the full mapping table, with the test that asserts each row and, where there is one, the end-to-end test that checks the core's behaviour.
8. **End-to-end.** An in-process HTTP stub on `127.0.0.1`, port 0, built on Network.framework's `NWListener` (works on the iOS simulator, needs no Python, no `unsafe`). It serves the provider, the provider-state endpoint, a pact URL and a two-route stub Pact Broker. The PactSwift mock server was evaluated as the stub provider and rejected (section 12.1).
9. **CI.** The iOS steps switch from `-scheme PactSwift` to `-scheme PactSwift-Package` (Xcode generates that scheme once a package has two products), and `simulator-test-report` gains `--expect-target`, so a scheme that silently drops a test target fails the job.

## 2. Fixed rules (carry into every commit)

- Swift tools 6.4, Xcode 27.2 only, Swift 6 language mode, iOS 17 / macOS 14 floor, arm64 only. Warnings are errors. `.strictMemorySafety()` and the six upcoming features are on every target, including the new ones (use the shared `swiftSettings`). No SwiftLint.
- `unsafe` code only in `Sources/PactFFI`. `Scripts/check-unsafe` scans every other Swift file, tests and comments included, for the word `unsafe`, `Unsafe…Pointer` and `@unchecked`: never write any of them outside `Sources/PactFFI`, not even in a comment or a fixture string.
- No `DispatchSemaphore`, no `.sync`, no `assumeIsolated`, no `nonisolated(unsafe)`, no locks (`NSLock`, `Mutex`, `os_unfair_lock`). `DispatchQueue.async` is allowed only in the stub server's Network callbacks, which Network requires.
- New tests use Swift Testing. No XCTest file in this PR (the failure path is a thrown error, already proven under XCTest by `XCTestRunTests`). No `@testable import` in the new test target: the tests reach the plan through `package` API.
- No Objective-C. No `Any` (`any Error` is fine). No `JSONSerialization`: decode with `Codable`.
- Never skip, disable or `withKnownIssue` a test, and never weaken an assertion to get green. If a test fails in a way this brief does not predict, stop and report to the coordinator with the output.
- Commits: semantic titles, each commit builds and passes its tests on its own, rebase-only merges. Review and CI fixes are `fixup! <planned title>` commits, squashed before merge with nmcc24's approval. Never force-push without nmcc24's approval at that time.
- Every commit message ends with exactly this trailer and nothing after it: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. No session links, no Claude links, no person's real name anywhere on GitHub; name a person only as `nmcc24`. Do not add an attribution comment or a "Generated by" footer to the PR body; if the tooling appends one, tell the coordinator (PR 29 review MF2).
- The executor has no Swift toolchain. CI on the draft PR is the compiler; read it with `gh api repos/nmcc24/PactSwift/commits/<sha>/check-runs` and the job logs. The orchestrator runs section 18 on the Mac.

## 3. Step 0, branch, PR

- **Step 0a: spikes first.** The orchestrator runs section 4 on the Mac before any code is written and records the output in `/mnt/project-files/reviews/pr9-spike-results.md` (the raw `SPIKE` lines, the two JSON documents, the `xcodebuild -list` output). The executor reads that file first. Several specifications below say "as spike S9-x showed": they are filled from that file, and the decision table in 4.4 says what changes when a spike disagrees with this brief.
- **Step 0b: base.** PR #30 is open and edits `Sources/PactFFI/FFIError.swift` (the core-message functions at the bottom) and `Tests/PactSwiftTests/Pact/RunTests.swift` (lines 81 and below). If #30 has merged (`gh api repos/nmcc24/PactSwift/pulls/30 --jq .merged` prints `true`), branch from the new `origin/main`. If not, branch from `0b2a8b5`, and before the first push rebase onto whatever `main` is then. PR 9 adds enum cases near the top of `FFIError.swift`, never touches its core-message functions, and adds one import line at the top of `RunTests.swift`, so the rebase should be clean. After the first push, a needed rebase is a force-push: ask nmcc24 first.
- Branch `feat/provider-verifier`. PR title `feat: Add provider verification as the PactSwiftVerifier product`. Open as a draft after commit 1 is pushed; mark ready only when CI is green, section 18 has passed on the Mac, and the open questions marked "blocks ready" are answered. Do not merge: an independent Opus review comes first.
- PR body: mirror `.github/PULL_REQUEST_TEMPLATE.md` (intro, `# 📝 Summary of Changes`, `# ⚠️ Items of Note`, `# 🧐🗒 Reviewer Notes` with `## 💁 Example` and `## 🔨 How To Test`). Items of Note must contain: the linking result (section 5) and that plan row 9's "additionally links" is satisfied by `PactFFI`; the threading decision; the changed behaviour (section 15.2); the spike results file; the scheme change in CI.

## 4. Spikes (run on the Mac before commit 1)

The spikes use a scratch package outside the repository, so nothing is committed, and two library products, so the same package answers the scheme question.

### 4.1 Setup

```bash
set -euo pipefail
sudo xcode-select -s /Applications/Xcode_27.2.app && xcodebuild -version
mkdir -p "$TMPDIR/pr9-spike" && cd "$TMPDIR/pr9-spike"
curl -fsSL --retry 3 -o PactFFI.xcframework.zip \
  https://github.com/nmcc24/PactSwift/releases/download/pact-ffi-0.5.13-1/PactFFI.xcframework.zip
shasum -a 256 PactFFI.xcframework.zip   # must be d479390521950e2637c68d4843737dfae528883ab738ac04fd5f81792b7c4527
unzip -q -o PactFFI.xcframework.zip
mkdir -p Sources/Spike Sources/Extra Tests/SpikeTests
echo 'public let extra = 1' > Sources/Extra/Extra.swift
```

`Package.swift`:

```swift
// swift-tools-version:6.4
import PackageDescription

let package = Package(
  name: "VerifierSpike",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "Spike", targets: ["Spike"]),
    .library(name: "Extra", targets: ["Extra"]),  // a second product, to see which schemes Xcode generates
  ],
  targets: [
    .binaryTarget(name: "CPactFFI", path: "PactFFI.xcframework"),
    .target(
      name: "Spike",
      dependencies: ["CPactFFI"],
      linkerSettings: [
        .linkedFramework("SystemConfiguration"),
        .linkedFramework("Security"),
        .linkedFramework("IOKit", .when(platforms: [.macOS])),
        .linkedFramework("UIKit", .when(platforms: [.iOS])),
      ]
    ),
    .target(name: "Extra"),
    .testTarget(name: "SpikeTests", dependencies: ["Spike"]),
  ],
  swiftLanguageModes: [.v6]
)
```

`Sources/Spike/Spike.swift` (spike code: no `strictMemorySafety`, so no `unsafe` markers):

```swift
import CPactFFI
import Foundation

public struct SpikeBroker: Sendable {
  public var url: String
  public var username: String? = nil
  public var password: String? = nil
  public var token: String? = nil
  public var pending = false
  public var wip: String? = nil
  public var tags: [String] = []
  public var branch: String? = nil
  public var selectors: [String] = []
  public var nilArrays = false  // pass NULL pointers for empty arrays instead of a valid pointer and length 0
  public init(url: String, username: String? = nil, password: String? = nil, token: String? = nil, pending: Bool = false,
              wip: String? = nil, tags: [String] = [], branch: String? = nil, selectors: [String] = [], nilArrays: Bool = false) {
    self.url = url; self.username = username; self.password = password; self.token = token; self.pending = pending
    self.wip = wip; self.tags = tags; self.branch = branch; self.selectors = selectors; self.nilArrays = nilArrays
  }
}

public struct SpikeConfig: Sendable {
  public var port: UInt16
  public var name: String?
  public var files: [String], dirs: [String], urls: [String]
  public var stateURL: String?, filterDescription: String?, filterState: String?
  public var consumers: [String]
  public var timeoutMs: UInt
  public var broker: SpikeBroker?
  public init(port: UInt16, name: String? = "VerifierTestProvider", files: [String] = [], dirs: [String] = [],
              urls: [String] = [], stateURL: String? = nil, filterDescription: String? = nil,
              filterState: String? = nil, consumers: [String] = [], timeoutMs: UInt = 5000, broker: SpikeBroker? = nil) {
    self.port = port; self.name = name; self.files = files; self.dirs = dirs; self.urls = urls
    self.stateURL = stateURL; self.filterDescription = filterDescription; self.filterState = filterState
    self.consumers = consumers; self.timeoutMs = timeoutMs; self.broker = broker
  }
}

public struct SpikeResult: Sendable {
  public let code: Int32
  public let output: String
  public let json: String
  public let seconds: Double
}

public enum Spike {
  public static func verify(_ c: SpikeConfig) -> SpikeResult {
    let start = Date()
    guard let h = pactffi_verifier_new_for_application("PactSwiftSpike", "0.0.0") else {
      return SpikeResult(code: -100, output: "new_for_application returned NULL", json: "", seconds: 0)
    }
    defer { pactffi_verifier_shutdown(h) }
    pactffi_verifier_set_provider_info(h, c.name, "http", "127.0.0.1", c.port, nil)
    for f in c.files { pactffi_verifier_add_file_source(h, f) }
    for d in c.dirs { pactffi_verifier_add_directory_source(h, d) }
    for u in c.urls { pactffi_verifier_url_source(h, u, nil, nil, nil) }
    if let b = c.broker {
      let rc = withCStrings(b.tags, nilWhenEmpty: b.nilArrays) { tags, tagCount in
        withCStrings(b.selectors, nilWhenEmpty: b.nilArrays) { selectors, selectorCount in
          pactffi_verifier_broker_source_with_selectors(
            h, b.url, b.username, b.password, b.token, b.pending ? 1 : 0, b.wip,
            tags, tagCount, b.branch, selectors, selectorCount, nil, 0)
        }
      }
      print("SPIKE broker_source_with_selectors returned \(rc)")
    }
    if c.filterDescription != nil || c.filterState != nil {
      pactffi_verifier_set_filter_info(h, c.filterDescription, c.filterState, 0)
    }
    if !c.consumers.isEmpty {
      withCStrings(c.consumers, nilWhenEmpty: false) { p, n in pactffi_verifier_set_consumer_filters(h, p, n) }
    }
    if let s = c.stateURL { pactffi_verifier_set_provider_state(h, s, 0, 1) }
    print("SPIKE set_verification_options returned \(pactffi_verifier_set_verification_options(h, 0, c.timeoutMs))")
    print("SPIKE set_coloured_output returned \(pactffi_verifier_set_coloured_output(h, 0))")
    let code = pactffi_verifier_execute(h)
    return SpikeResult(code: code, output: take(pactffi_verifier_output(h, 1)), json: take(pactffi_verifier_json(h)),
                       seconds: Date().timeIntervalSince(start))
  }

  /// Creates, cleans up and frees a mock server: three calls that take MANAGER or PACT_HANDLES.
  public static func mockServerRoundTrip() -> Double {
    let start = Date()
    let pact = pactffi_new_pact("spike-consumer", "spike-provider")
    let port = pactffi_create_mock_server_for_transport(pact, "127.0.0.1", 0, "http", nil)
    _ = pactffi_cleanup_mock_server(port)
    _ = pactffi_free_pact_handle(pact)
    return Date().timeIntervalSince(start)
  }

  static func withCStrings<R>(_ s: [String], nilWhenEmpty: Bool,
                              _ body: (UnsafePointer<UnsafePointer<CChar>?>?, UInt16) -> R) -> R {
    if s.isEmpty && nilWhenEmpty { return body(nil, 0) }
    let copies = s.map { strdup($0) }
    defer { copies.forEach { free($0) } }
    let pointers: [UnsafePointer<CChar>?] = copies.map { UnsafePointer($0) } + [nil]
    return pointers.withUnsafeBufferPointer { body($0.baseAddress, UInt16(s.count)) }
  }

  static func take(_ p: UnsafePointer<CChar>?) -> String {
    guard let p else { return "<NULL>" }
    defer { pactffi_string_delete(UnsafeMutablePointer(mutating: p)) }
    return String(cString: p)
  }
}
```

`Tests/SpikeTests/StubServer.swift` and `Tests/SpikeTests/Pacts.swift`: copy them verbatim from section 13 (the same files become the test support in commit 4, so the spike also proves they compile under Swift 6). Add `withTemporaryDirectory` from section 13.3.

`Tests/SpikeTests/SpikeTests.swift`:

```swift
import Foundation
import Spike
import Testing

private func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
  await withCheckedContinuation { continuation in
    DispatchQueue(label: "spike.verifier").async { continuation.resume(returning: work()) }
  }
}

private func dump(_ name: String, _ r: SpikeResult) {
  print("SPIKE \(name): code=\(r.code) seconds=\(String(format: "%.2f", r.seconds))")
  print("SPIKE \(name) output>>>\n\(r.output)\n<<<")
  print("SPIKE \(name) json>>>\n\(r.json)\n<<<")
}

private func requests(_ name: String, _ stub: StubServer) async {
  for r in await stub.log.requests {
    print("SPIKE \(name) request: \(r.method) \(r.path) headers=\(r.headers.sorted { $0.key < $1.key }) body=\(r.text)")
  }
}

@Suite(.serialized) struct VerifierSpike {
  // S9-A: a file source passes; the stub compiles and serves.
  @Test func a_fileSource() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path])
        let r = await offPool { Spike.verify(config) }
        dump("a_fileSource", r); await requests("a_fileSource", stub)
        #expect(r.code == 0)
      }
    }
  }

  // S9-B: a status mismatch and a body mismatch: codes, output and JSON shape.
  @Test func b_mismatches() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      for (name, handler) in [("b_status", Pacts.provider(status: 500)),
                              ("b_body", Pacts.provider(body: #"{"id": "one", "name": "Mary"}"#))] {
        try await withStubServer(handler) { stub in
          let config = SpikeConfig(port: stub.port, files: [file.path])
          dump(name, await offPool { Spike.verify(config) })
        }
      }
    }
  }

  // S9-C: the provider-state request (body or query, setup only, before the interaction?), and states without a URL.
  @Test func c_providerState() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(states: [.init(name: "user 1 exists", paramsJSON: #"{"id": 1}"#)]),
                                 named: "user.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let withURL = SpikeConfig(port: stub.port, files: [file.path], stateURL: "http://127.0.0.1:\(stub.port)/provider-states")
        dump("c_withURL", await offPool { Spike.verify(withURL) }); await requests("c_withURL", stub)
      }
      try await withStubServer(Pacts.provider()) { stub in
        let noURL = SpikeConfig(port: stub.port, files: [file.path])
        dump("c_noURL", await offPool { Spike.verify(noURL) })
      }
    }
  }

  // S9-D: does a directory source filter by provider name? Does a file source?
  @Test func d_directory() async throws {
    try await withTemporaryDirectory { dir in
      _ = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      _ = try Pacts.write(Pacts.pact(provider: "OtherProvider", interactions: [.init(description: "other", path: "/other")]),
                          named: "other.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        for (name, provider) in [("d_named", Optional("VerifierTestProvider")), ("d_unnamed", nil)] {
          let config = SpikeConfig(port: stub.port, name: provider, dirs: [dir.path])
          dump(name, await offPool { Spike.verify(config) })
        }
        let file = SpikeConfig(port: stub.port, name: nil, files: [dir.appending(path: "user.json").path])
        dump("d_fileUnnamed", await offPool { Spike.verify(file) })
      }
    }
  }

  // S9-E: an empty directory.
  @Test func e_emptyDirectory() async throws {
    try await withTemporaryDirectory { dir in
      let config = SpikeConfig(port: 1, dirs: [dir.path])
      dump("e_empty", await offPool { Spike.verify(config) })
    }
  }

  // S9-F: are the state and description filters regular expressions, and does an alternation select both?
  @Test func f_filters() async throws {
    try await withTemporaryDirectory { dir in
      let a = Pacts.Entry(description: "a request for user 1", states: [.init(name: "state A")], path: "/users/1")
      let b = Pacts.Entry(description: "a request for user 2", states: [.init(name: "state B")], path: "/users/2")
      let c = Pacts.Entry(description: "a request for user 3", path: "/users/3")
      let file = try Pacts.write(Pacts.pact(interactions: [a, b, c]), named: "three.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let runs: [(String, String?, String?)] = [
          ("f_stateA", nil, "state A"),
          ("f_stateAlternation", nil, "(?:state A)|(?:state B)"),
          ("f_stateSubstring", nil, "state"),
          ("f_descriptionAlternation", "(?:for user 1)|(?:for user 3)", nil),
        ]
        for (name, description, state) in runs {
          let config = SpikeConfig(port: stub.port, files: [file.path], filterDescription: description, filterState: state)
          dump(name, await offPool { Spike.verify(config) })
        }
      }
    }
  }

  // S9-F2: a pact from a URL, and the consumer filter.
  @Test func f2_urlAndConsumers() async throws {
    try await withTemporaryDirectory { dir in
      _ = try Pacts.write(Pacts.user(consumer: "ConsumerA"), named: "a.json", in: dir)
      _ = try Pacts.write(Pacts.pact(consumer: "ConsumerB", interactions: [.init(description: "b only", path: "/users/9")]),
                          named: "b.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let url = SpikeConfig(port: stub.port, urls: ["http://127.0.0.1:\(stub.port)/pacts/user.json"])
        dump("f2_url", await offPool { Spike.verify(url) })
        let consumers = SpikeConfig(port: stub.port, dirs: [dir.path], consumers: ["ConsumerA"])
        dump("f2_consumers", await offPool { Spike.verify(consumers) })
      }
    }
  }

  // S9-G: does a mock server wait for a verification in flight? The verifier is held inside a provider request.
  @Test func g_lock() async throws {
    let gate = Gate()
    let (arrived, arrival) = AsyncStream.makeStream(of: Void.self)
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer({ _ in
        arrival.yield()
        await gate.wait()
        return .json(200, #"{"id": 42, "name": "Ann"}"#)
      }) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path], timeoutMs: 30_000)
        async let result = offPool { Spike.verify(config) }
        for await _ in arrived { break }
        let seconds = await offPool { Spike.mockServerRoundTrip() }
        print("SPIKE g_lock: a mock server round trip took \(seconds) s while a verification waited")
        await gate.open()
        dump("g_lock", await result)
        #expect(seconds < 1)
      }
    }
  }

  // S9-H: four verifications at once, each on its own queue.
  @Test func h_parallel() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path])
        let codes = await withTaskGroup(of: Int32.self) { group in
          for _ in 0..<4 { group.addTask { await offPool { Spike.verify(config) }.code } }
          return await group.reduce(into: []) { $0.append($1) }
        }
        print("SPIKE h_parallel codes=\(codes)")
        #expect(codes == [0, 0, 0, 0])
      }
    }
  }

  // S9-I: what the verifier sends to a broker, with selectors and with NULL arrays.
  @Test func i_broker() async throws {
    try await withStubServer(Pacts.broker()) { stub in
      let base = "http://127.0.0.1:\(stub.port)"
      let full = SpikeBroker(url: base, token: "test-token", pending: true, wip: "2024-12-30", tags: ["test", "unit"],
                             branch: "main", selectors: [#"{"consumer":"Test-app","fallbackTag":"main","latest":true,"tag":"prod"}"#])
      dump("i_full", await offPool { Spike.verify(SpikeConfig(port: 1, broker: full)) })
      let basic = SpikeBroker(url: base, username: "test-user", password: "test-pass", nilArrays: true)
      dump("i_basicNilArrays", await offPool { Spike.verify(SpikeConfig(port: 1, broker: basic)) })
      let empty = SpikeBroker(url: base, username: "test-user", password: "test-pass")
      dump("i_basicEmptyArrays", await offPool { Spike.verify(SpikeConfig(port: 1, broker: empty)) })
      await requests("i_broker", stub)
    }
  }

  // S9-J: the request timeout.
  @Test func j_timeout() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer({ _ in
        try? await Task.sleep(for: .seconds(5))
        return .json(200, #"{"id": 42, "name": "Ann"}"#)
      }) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path], timeoutMs: 1000)
        dump("j_timeout", await offPool { Spike.verify(config) })
      }
    }
  }
}
```

`Gate` is in section 13.4; copy it into `SpikeTests` as well.

### 4.2 Commands and what to record

```bash
cd "$TMPDIR/pr9-spike"
PACT_LOG_LEVEL=info swift test 2>&1 | tee macos.log; grep -c '^SPIKE' macos.log
xcodebuild -list 2>&1 | tee schemes.txt
UDID="$(/path/to/PactSwift/Scripts/ci-simulator 'iOS 27.2')"; xcrun simctl boot "$UDID" || true
xcodebuild test -scheme VerifierSpike-Package -destination "id=$UDID" -resultBundlePath ios.xcresult 2>&1 | tee ios.log
grep '^SPIKE' ios.log | head -5 || xcrun xcresulttool export diagnostics --path ios.xcresult --output-path ios-diag
xcodebuild test -scheme Spike -destination "id=$UDID" 2>&1 | tail -n 5 | tee product-scheme.txt
xcodebuild build -scheme VerifierSpike-Package -destination generic/platform=iOS 2>&1 | tail -n 3 | tee device.txt
```

Use the scheme names `xcodebuild -list` prints if they differ. Record in `reviews/pr9-spike-results.md`: every `SPIKE` line from both platforms, the JSON documents of `a_fileSource`, `b_status` and `b_body` verbatim, `schemes.txt`, `product-scheme.txt`, `device.txt`, and any compile error of `StubServer.swift`.

### 4.3 What each spike answers

| Spike | Question | Expected (this brief's assumption) |
|---|---|---|
| S9-0 (compile of the spike package) | Does the `NWListener` stub compile under Swift 6 with no `@unchecked`? | Yes: Network's `NWListener`, `NWConnection` and `NWListener.State` are `Sendable` in the Xcode 27 SDK. |
| S9-A | Does the minimal handle API flow verify a file against the stub, on macOS and on the iOS 27.2 simulator? Return code? | `code=0` on both. |
| S9-B | Mismatch return code; the `output` text; the JSON shape (`result`, `output`, `errors`, `interactionResults`, the `mismatch` object). | `code=1`; JSON as the header describes; each mismatch has a human-readable text. |
| S9-C | Provider-state request with `body=1`: method, path, `Content-Type`, JSON body keys (`state`, `params`, `action`); sent before the interaction; no teardown request. Without a URL, does the run still pass? | POST JSON `{"action":"setup","params":{"id":1},"state":"user 1 exists"}` first; no teardown; passes without a URL. |
| S9-D | Directory source filtered by provider name; `NULL` name; file source with `NULL` name. | Named: only `user.json` verified, passes. Unnamed: no pact matches the default name `provider`, fails with "no pacts". File with `NULL` name: verified. |
| S9-E | Empty directory: code and text. | Non-zero, output says no pacts were found. |
| S9-F | Are `filter_state` and `filter_description` regular expressions, and does `(?:a)\|(?:b)` select both? Does "state" select both (partial match)? | Regex, partial match: `f_stateA` 1, alternation 2, substring 2, description alternation 2 interactions. |
| S9-F2 | URL source; consumer filter. | URL verifies; consumers selects only ConsumerA's interaction. |
| S9-G | Does a mock-server round trip wait for a verification in flight? | No: under 1 s. |
| S9-H | Four verifications in parallel. | All `0`. |
| S9-I | Index `GET /` with `Authorization: Bearer test-token` / `Basic …`; `POST …/for-verification` body keys and values; `broker_source_with_selectors` return value; NULL arrays accepted. | Body has `consumerVersionSelectors`, `providerVersionTags`, `providerVersionBranch`, `includePendingStatus`, `includeWipPactsSince`; return 0; no crash with NULL or empty arrays; execute non-zero (no pacts). |
| S9-J | Is `request_timeout` honoured? | Fails after about 1 s, well before 5 s. |
| S9-K (`device.txt`) | Does a package linking the verifier build for a generic iOS device with IOKit macOS-only? | `BUILD SUCCEEDED`. |
| S9-L (`schemes.txt`, `product-scheme.txt`) | With two products, which schemes exist, and does a product scheme run the tests? | `VerifierSpike-Package` exists and runs `SpikeTests`; the product scheme `Spike` has no test action (or runs none). |

### 4.4 Decision table: when a spike disagrees

| Result | Action |
|---|---|
| S9-0 fails because a Network type is not `Sendable` | Make `StubServer` an `actor` that owns the listener, keep the free functions taking only `Sendable` values, and retry. If `NWConnection` itself cannot cross into a `Task`, stop and report: there is no stub without `@unchecked`, and the owner decides (open question 9). |
| S9-A fails on either platform, or S9-K fails | Stop and report. The PR cannot meet its acceptance. |
| S9-B shape differs from section 11.2 | Adapt the private decoding types in `VerificationReport.swift` to the recorded JSON; the public `VerificationReport` stays as specified. Commit the two recorded documents as the decoding fixtures. |
| S9-C sends a query or `PUT`, or a teardown | The plan row stays (`body: true, teardown: false`, the 1.x command-line defaults); the end-to-end test asserts what S9-C recorded. |
| S9-D: a directory is not filtered by name | Drop validation rule V5 (directory needs a name) and its test; the directory test then puts only one provider's pact in the directory. |
| S9-F: `filter_state` is not a regex (exact match) | Multiple `.states` values cannot be expressed: reject more than one value with `invalidOptions` (rule V8b) and say so in DocC. Same for descriptions. A single value keeps its 1.x meaning either way. |
| S9-G: the round trip waits | Stop and report: the design then needs the owner (a verification would hold up every mock server in the process). |
| S9-H: parallel runs fail or interfere | Use one shared serial executor: `VerifierExecutor.shared`, a single queue, so verifications in one process run one at a time. Document it; the parallel test then asserts all pass, serialised. |
| S9-I: field names differ | The broker test asserts the recorded names. A crash or non-zero return with NULL arrays: the FFI layer already never passes NULL (section 6.4), so nothing changes; record it. |
| S9-J: timeout not honoured | Remove `requestTimeout` from the public API, remove `setVerificationOptions` from the plan, and drop the timeout test. Record. |
| S9-L: no `-Package` scheme, or the product scheme runs every test target | Keep `-scheme PactSwift` in CI; the `--expect-target` gate (commit 7) still proves the verifier tests run. |

## 5. Package and linking

### 5.1 Evidence (symbol analysis of the released xcframework)

Run in the planning container with `llvm-nm` on the three slices of `pact-ffi-0.5.13-1`:
- External symbols the archive needs: macOS 845, iOS simulator 669, iOS device 670.
- IOKit (`_IO…`, `_kIO…`): 14 on macOS, all in the `sysinfo` crate's object file (`IOHIDEventSystemClient…`, `IOServiceMatching`, `IORegistryEntry…`): 0 on both iOS slices.
- Security (`_Sec…`, `_kSec…`, `_SSL…`): 252 on macOS, 195 on each iOS slice. `UIApplicationMain` and Objective-C runtime symbols appear on iOS (the reason for UIKit).
- A member-level reachability closure from the mock-server functions `PactFFI` uses today and from all `pactffi_verifier_*` functions gives the same 331 archive members: the `pact_ffi` crate is one object file, so a consumer-only binary already loads the members the verifier needs, and the verifier adds no framework.

Conclusion for row 9's check: the verifier needs `SystemConfiguration`, `Security`, `IOKit` (macOS only) and `UIKit` (iOS only), exactly `PactFFI`'s linker settings. IOKit is not needed on iOS because no iOS slice references it. Confirmed on the Mac by the simulator test run and the generic device build (section 18).

### 5.2 `Package.swift` (commit 3)

```swift
  products: [
    .library(name: "PactSwift", targets: ["PactSwift"]),
    .library(name: "PactSwiftVerifier", targets: ["PactSwiftVerifier"]),
  ],
  targets: [
    cPactFFI,
    .target(name: "PactFFI", …unchanged…),
    .target(name: "PactSwift", dependencies: ["PactFFI"], swiftSettings: swiftSettings),
    // Provider verification, a product of its own so consumer-only users never build it. It needs no framework
    // beyond PactFFI's: the core's verifier references the same ones as its mock server.
    .target(name: "PactSwiftVerifier", dependencies: ["PactFFI"], swiftSettings: swiftSettings),
    .testTarget(name: "PactFFITests", dependencies: ["PactFFI"], swiftSettings: swiftSettings),
    .testTarget(name: "PactSwiftTests", dependencies: ["PactSwift", "PactFFI"], swiftSettings: swiftSettings),
    .testTarget(
      name: "PactSwiftVerifierTests", dependencies: ["PactSwiftVerifier", "PactFFI"], swiftSettings: swiftSettings),
  ],
```

The verifier target does not depend on `PactSwift`: nothing is shared but `PactFFI`, and a provider-only test bundle should not build the consumer DSL.

## 6. The `PactFFI` layer (commits 1 and 2)

### 6.1 The version moves into `PactFFI` (commit 1)

The verifier passes the library's name and version to `pactffi_verifier_new_for_application` (the core uses them when it publishes results). `PactSwiftVersion` lives in the `PactSwift` target, which the verifier must not depend on. Move it:
- New file `Sources/PactFFI/PactSwiftVersion.swift` with the enum exactly as it is today, including the comment "PR 11's release script owns this line.", and a one-line doc that both products report it.
- `Sources/PactSwift/PactSwift.swift` keeps only its header comment; change the first line to `// PactSwift 2.0: values, interactions and the scoped run. Provider verification is the PactSwiftVerifier product.`
- `Tests/PactSwiftTests/Pact/RunTests.swift`: add `import PactFFI` after `import Foundation` (it reads `PactSwiftVersion.current`). Nothing else in that file.
- `Sources/PactSwift/Pact.swift` already imports `PactFFI`: no change.

### 6.2 Plan types (`Sources/PactFFI/VerifierPlan.swift`, commit 2)

```swift
/// One call of the Pact core's verifier API, with exactly the arguments it is made with. A `VerifierPlan`
/// is an ordered list of them; `VerifierExecutor` makes each call, in order, and no other configuration call.
package enum VerifierCall: Sendable, Hashable {
  /// `pactffi_verifier_set_provider_info`. A nil string is passed as NULL, which the core reads as its default
  /// (name "provider", scheme "http", host "localhost", path "/").
  case setProviderInfo(name: String?, scheme: String?, host: String?, port: UInt16, path: String?)
  case addFileSource(String)                     // pactffi_verifier_add_file_source
  case addDirectorySource(String)                // pactffi_verifier_add_directory_source
  case urlSource(url: String, username: String?, password: String?, token: String?)  // pactffi_verifier_url_source
  /// `pactffi_verifier_broker_source_with_selectors`. Each selector is one JSON object as text.
  case brokerSourceWithSelectors(
    url: String, username: String?, password: String?, token: String?,
    enablePending: Bool, includeWIPPactsSince: String?,
    providerTags: [String], providerBranch: String?,
    consumerVersionSelectors: [String], consumerVersionTags: [String])
  case setFilterInfo(description: String?, state: String?, noState: Bool)  // pactffi_verifier_set_filter_info
  case setConsumerFilters([String])                                       // pactffi_verifier_set_consumer_filters
  case setProviderState(url: String, teardown: Bool, body: Bool)          // pactffi_verifier_set_provider_state
  case setVerificationOptions(disableSSLVerification: Bool, requestTimeoutMilliseconds: UInt64)
  case setPublishOptions(providerVersion: String, buildURL: String?, providerTags: [String], providerBranch: String?)
  case setColouredOutput(Bool)                                            // pactffi_verifier_set_coloured_output
}

package struct VerifierPlan: Sendable, Hashable {
  package var calls: [VerifierCall]
  package init(calls: [VerifierCall]) { self.calls = calls }
}

/// What `pactffi_verifier_execute` returned, with the verifier's text output (ANSI codes stripped) and its JSON
/// report. Either string is nil when the core returned NULL.
package struct VerifierOutcome: Sendable, Hashable {
  package let code: Int32
  package let output: String?
  package let json: String?
}
```

### 6.3 The executor (`Sources/PactFFI/VerifierExecutor.swift`, commit 2)

```swift
internal import CPactFFI
internal import Dispatch

/// Runs one provider verification. `pactffi_verifier_execute` blocks its thread for the whole verification: it
/// builds a tokio runtime of its own and waits on it while the core calls the provider (and the broker). So the
/// whole verification is one synchronous method of this actor, whose executor is a serial queue created for
/// this verification alone:
/// - it never runs on Swift's cooperative pool, because the method is isolated to this actor;
/// - it never runs on `PactCoreActor`'s queue, so mock-server calls never queue behind it. The verifier code in
///   the core takes neither `MANAGER` nor `PACT_HANDLES`, which only the mock-server functions use;
/// - parallel verifications get parallel queues.
/// The queue is at default QoS, the QoS of the tokio workers it waits on, as for `PactCoreActor`. The core has no
/// way to stop a verification in progress, so nothing here reacts to task cancellation.
package actor VerifierExecutor {
  private let queue: DispatchSerialQueue

  package init() {
    queue = DispatchSerialQueue(label: "pactswift.verifier", qos: .default, autoreleaseFrequency: .workItem)
  }

  package nonisolated var unownedExecutor: UnownedSerialExecutor {
    unsafe queue.asUnownedSerialExecutor()
  }

  /// Creates the verifier, makes every call of `plan` in order, runs it, reads its output and frees it.
  /// `application` and `version` name the library to the core.
  package func execute(_ plan: VerifierPlan, application: String, version: String) throws(FFIError) -> VerifierOutcome
}
```

Body of `execute`, in this order, all synchronous:
1. `PactLogging.bootstrap()`.
2. `pactffi_verifier_new_for_application(application, version)` through `withCString(_:argument:_:argument:_:)`. A NULL result throws `.verifierUnavailable`. The handle is an `OpaquePointer` and never leaves this method.
3. `defer { unsafe pactffi_verifier_shutdown(handle) }`, placed right after the NULL check, so every later throw frees it.
4. `for call in plan.calls { try Self.apply(call, to: handle) }`.
5. `let code = unsafe pactffi_verifier_execute(handle)`.
6. `output` from `pactffi_verifier_output(handle, 1)` and `json` from `pactffi_verifier_json(handle)`, each copied and freed with the new `takeOwnedCString(_ p: UnsafePointer<CChar>?)` overload (section 6.4).
7. Return `VerifierOutcome(code:output:json:)`.

`private static func apply(_ call: VerifierCall, to handle: OpaquePointer) throws(FFIError)` is one `switch` with one FFI call per case and nothing else, so a reviewer can check the mapping case by case:
- Every `String?` goes through `withOptionalCString(_:argument:_:)`, every `String` through `withCString`, every `[String]` through `withCStringArray` (6.4). The `argument:` names are the C parameter names (`name`, `scheme`, `host`, `path`, `file`, `directory`, `url`, `username`, `password`, `token`, `include_wip_pacts_since`, `provider_tags`, `provider_branch`, `consumer_version_selectors`, `consumer_version_tags`, `filter_description`, `filter_state`, `consumer_filters`, `provider_version`, `build_url`).
- `Bool` becomes `UInt8` 1 or 0. `requestTimeoutMilliseconds` becomes `CUnsignedLong` (`UInt` on arm64; the plan never produces more than `UInt64(UInt.max)`).
- Functions that return `int` (`broker_source_with_selectors`, `set_verification_options`, `set_publish_options`, `set_coloured_output`) throw `.verifierRejected(function: "<C name>", code: rc)` when the result is not 0. The others return `void`.

### 6.4 C strings (`Sources/PactFFI/CString.swift`, commit 2)

Add, next to the existing helpers:

```swift
/// Runs `body` with `strings` as a C array of NUL-terminated strings and its length. The pointer is never NULL,
/// even for an empty array (the core's Rust side must not be handed a NULL slice), and the array ends with an
/// extra NULL entry that the length does not count. The copies are freed when `body` returns.
func withCStringArray<R>(
  _ strings: [String],
  argument: String,
  _ body: (UnsafePointer<UnsafePointer<CChar>?>, UInt16) throws(FFIError) -> R
) throws(FFIError) -> R
```

Implementation: `guard strings.count <= Int(UInt16.max) else { throw .tooManyValues(argument:count:) }`; reject any string containing NUL with `.invalidCString(argument:)` before allocating; copy each with `strdup` (`internal import Darwin`), `defer` free every copy; build `[UnsafePointer<CChar>?]` from the copies plus a trailing `nil`; call `body` inside `withUnsafeBufferPointer` with `buffer.baseAddress!` (non-empty by construction, so the force-unwrap cannot fail; write `guard let base = buffer.baseAddress else { preconditionFailure(...) }` if the reviewer prefers). Every pointer operation is marked `unsafe`.

Also add the overload `@unsafe func takeOwnedCString(_ p: UnsafePointer<CChar>?) -> String?` that copies and then calls `pactffi_string_delete(UnsafeMutablePointer(mutating: p))`: the verifier's output functions return `const char *` that the caller frees.

### 6.5 `FFIError` (commit 2)

Add three cases and their descriptions, after `tlsCertificateUnavailable` in the enum and the `switch`. Do not touch the core-message functions (#30 rewrites them).

```swift
  case tooManyValues(argument: String, count: Int)     // "argument 'x' has N values; the core takes at most 65535"
  case verifierUnavailable                             // "pactffi_verifier_new_for_application returned NULL"
  case verifierRejected(function: String, code: Int32) // "<function> returned <code>"
```

`code` returns the `code` of `verifierRejected`.

### 6.6 Tests in `PactFFITests` (commit 2)

`Tests/PactFFITests/VerifierExecutorTests.swift`, Swift Testing, `import PactFFI` (no `@testable`). These need the core but no network:
- `nulInAFileSourceIsRejected`: plan `[.addFileSource("a\0b")]` → throws `FFIError.invalidCString(argument: "file")`.
- `tooManyConsumerFiltersAreRejected`: 65,536 values in `.setConsumerFilters` → throws `.tooManyValues(argument: "consumer_filters", count: 65536)`.
- `missingPactFileFails`: provider info on port 1, `.addFileSource("/nonexistent/pactswift-\(UUID()).json")`, `.setColouredOutput(false)` → `outcome.code != 0`, `outcome.output` not nil.
- `emptyArraysAreAccepted`: `.brokerSourceWithSelectors` to `http://127.0.0.1:1` with every array empty and every optional nil → no throw (return 0), `outcome.code != 0` (nothing listens), no crash. This is the NULL-slice guard.
- `outputHasNoEscapeCodes`: the run of `missingPactFileFails` → `!(outcome.output ?? "").contains("\u{1B}[")`.

`Tests/CompileFailures/VerifierExecuteOffTheExecutor.swift`:

```swift
// expect-error: actor-isolated instance method 'execute
import PactFFI

func executeOffTheExecutor(_ executor: VerifierExecutor, _ plan: VerifierPlan) throws {
  _ = try executor.execute(plan, application: "a", version: "1")
}
```

If the compiler's text differs, use the Mac's actual message in the pattern (and say so in the commit body).

## 7. The public API (`Sources/PactSwiftVerifier`, commit 3)

Files: `ProviderVerifier.swift`, `ProviderVerifier+Options.swift`, `ProviderVerifier+Provider.swift`, `ProviderVerifier+Error.swift`, `PactBroker.swift`, `VersionSelector.swift`, `WIPPacts.swift`, `VerificationReport.swift`, `Options+Plan.swift`. Every public type is `Sendable` and `Hashable` (except `VerificationError`, which is `Error, Sendable`). DocC on every public symbol. `public import Foundation` where `URL`, `Date` or `Duration`-taking signatures are public; `internal import PactFFI` everywhere except `Options+Plan.swift`, which needs `package import PactFFI` because `plan()` returns a `PactFFI` type.

```swift
/// Verifies a provider against pacts. Every failure is thrown at the caller's `try await`: the library records no
/// test issue itself, so it reports the same way under XCTest and Swift Testing.
public struct ProviderVerifier: Sendable {
  public init() {}

  /// Runs the verification and returns its report.
  ///
  /// The verification runs on an executor of its own, never on the caller's thread or Swift's cooperative
  /// pool, and does not hold up mock servers in the same process. It cannot be interrupted: a task cancelled
  /// before the run starts throws ``VerificationError/cancelled``; a run that has started finishes, each provider
  /// request bounded by ``Options/requestTimeout``. A test-framework time limit fails the test but does not stop
  /// the core.
  @discardableResult
  public func verify(options: Options) async throws(VerificationError) -> VerificationReport
}

extension ProviderVerifier {
  public struct Provider: Sendable, Hashable {
    /// - name: the provider's name as written in the pacts. Required for a `.directories` source (the core
    ///   verifies only the pacts for this provider) and must be nil or equal to `PactBroker.providerName` for a
    ///   broker source, which always uses the broker's name.
    /// - url: scheme (`http` or `https`), host and base path of the provider. Its port, if any, must equal `port`.
    ///   Without it the core calls `http://localhost:<port>`, the 1.x command-line default.
    public init(name: String? = nil, url: URL? = nil, port: Int)
  }

  public struct Options: Sendable, Hashable {
    public enum PactsSource: Sendable, Hashable {
      case broker(PactBroker), directories([String]), files([String]), urls([URL])
    }
    public enum FilterPacts: Sendable, Hashable {
      case noState, states([String]), descriptions([String]), consumers([String])
    }
    public init(
      provider: Provider,
      pactsSource: PactsSource,
      filter: FilterPacts? = nil,
      stateChangeURL: URL? = nil,
      requestTimeout: Duration = .seconds(5)
    )
  }

  public enum VerificationError: Error, Sendable, CustomStringConvertible, LocalizedError {
    /// The options cannot be verified; nothing was sent to the provider.
    case invalidOptions(reason: String)
    /// The core verified the pacts and at least one interaction failed (or no pact was found).
    case verificationFailed(VerificationReport)
    /// The core's verifier failed in a way other than a failed verification.
    case coreFailure(code: Int32?, message: String)
    /// The task was cancelled before the verification started.
    case cancelled
  }
}

public struct PactBroker: Sendable, Hashable {
  public enum Authentication: Sendable, Hashable { case auth(SimpleAuth), token(APIToken) }
  public struct SimpleAuth: Sendable, Hashable { public init(username: String, password: String) }
  public struct APIToken: Sendable, Hashable { public init(_ token: String) }
  public struct VerificationResults: Sendable, Hashable {
    public init(providerVersion version: String, providerTags tags: [String]? = nil,
                providerBranch branch: String? = nil, buildURL: URL? = nil)
  }
  public init(url: URL, auth: Authentication, providerName: String, consumerTags: [VersionSelector]? = nil,
              includePending: Bool? = nil, includeWIP: WIPPacts? = nil,
              publishResults verificationResults: VerificationResults? = nil)
}

public struct VersionSelector: Codable, Sendable, Hashable {
  public init(tag: String, fallbackTag: String? = nil, latest: Bool = true, consumer: String? = nil)
}

public struct WIPPacts: Sendable, Hashable {
  /// - since: the first day of WIP pacts, sent as a calendar day (`yyyy-MM-dd`) in the current time zone.
  public init(since date: Date)
}
```

Stored properties stay internal (`let`), as in 1.x; tests read them through the plan. The DocC of every `Options`, `Provider`, `PactBroker`, `VerificationResults`, `WIPPacts` and `VersionSelector` parameter names the core call and argument it becomes (section 9, third column), so the docs say exactly what each option does in the core (L14). `VersionSelector` keeps the 1.x stored properties and synthesised `Codable` (so `nil` optionals are omitted, as in 1.x).

`verify(options:)`:
1. `let plan = try options.plan()` (throws `invalidOptions`).
2. `guard !Task.isCancelled else { throw .cancelled }`.
3. `outcome = try await VerifierExecutor().execute(plan, application: "PactSwift", version: PactSwiftVersion.current)` inside `do throws(FFIError)`; map a thrown `FFIError` with `VerificationError(_ error: FFIError)`: `invalidCString` and `tooManyValues` become `.invalidOptions(reason: error.description)`; everything else `.coreFailure(code: error.code, message: error.description)`.
4. `let report = VerificationReport(outcome)`.
5. `switch outcome.code`: `0` returns `report`; `1` throws `.verificationFailed(report)`; anything else throws `.coreFailure(code: outcome.code, message: report.output.isEmpty ? "pactffi_verifier_execute returned \(code)" : report.output)`. If S9-E shows "no pacts" returns another code than 1, map that code to `.verificationFailed` too and record it in a comment citing the spike.

## 8. Threading, cancellation and time limits (summary of 6.3 and 7)

- The only blocking call is `pactffi_verifier_execute`, plus the short configuration calls around it, all inside `VerifierExecutor.execute`, isolated to a per-verification actor on its own `DispatchSerialQueue`. The compile-failure fixture proves the method cannot be called synchronously from outside the actor.
- `PactCoreActor` is never involved. The core-executor survey (core-executor brief, D2) lists every function that takes `MANAGER` or `PACT_HANDLES`; no `pactffi_verifier_*` function is among them. S9-G and the permanent test `mockServersRunDuringAVerification` (12.5) check it.
- Each verification has one GCD thread blocked for its duration plus the tokio worker threads the core starts. Many parallel verifications cost many threads; that is a property of the core, documented in DocC.
- Cancellation: checked once, before the hop. Not checked after the run: a finished run's result is returned or thrown as it is.
- Time limits: `requestTimeout` (`set_verification_options`) bounds each provider request; the state-change requests retry on 5xx, 408 and 429 up to 8 times with back-off (header line 4520; `PACT_PROVIDER_STATE_CHANGE_RETRIES` changes it), which DocC on `stateChangeURL` mentions.

## 9. Option mapping (L14): what is asserted, and where

"Plan test" asserts the `VerifierCall` value in `options.plan().calls` without the core. "End-to-end" runs the core against the stub. The 1.x column is the argument 1.x passed to its command-line verifier. Test files are under `Tests/PactSwiftVerifierTests/`.

| # | 1.x option (command-line argument) | 2.0 FFI call and argument | Plan test | End-to-end test |
|---|---|---|---|---|
| 1 | `Provider.port` (`--port N`) | `set_provider_info` `port = N` (validated 1...65535) | `OptionsPlanTests.providerURLAndPort`, `.directorySource` | every `VerificationTests` run (stub port) |
| 2 | `Provider.url` (`--hostname <absoluteString>`, which the 1.x CLI read as a host name) | `set_provider_info` `scheme` = URL scheme, `host` = URL host, `path` = URL path or NULL when empty or `/`; no URL: all three NULL (core defaults `http`, `localhost`, `/`) | `providerURLAndPort`, `providerWithoutURL` | every run (`http://127.0.0.1`) |
| 3 | `PactBroker.providerName` (`--provider-name`, broker only) | `set_provider_info` `name` = broker name; for other sources `Provider.name` or NULL | `brokerWithToken` | `verifiesADirectory` (name selects the pact) |
| 4 | `.files` (`--file p`, each) | `add_file_source(p)`, each, in order | `fileSources` | `ProviderVerifierTests.verifyReturnsTheReportOnSuccess` |
| 5 | `.directories` (`--dir d`) | `add_directory_source(d)` | `directorySource` | `verifiesADirectory`, `emptyDirectoryFails` |
| 6 | `.urls` (`--url u`) | `url_source(u.absoluteString, NULL, NULL, NULL)` | `urlSource` | `verifiesAPactFromAURL` |
| 7 | broker URL (`--broker-url`) | `broker_source_with_selectors` `url` = `url.absoluteString`; this variant is used for every broker source (2.0 change, 15.2) | `brokerWithToken` | `BrokerRequestTests` (both) |
| 8 | `.auth(SimpleAuth)` (`--user`, `--password`) | `username`, `password`; `token` NULL | `brokerWithBasicAuth` | `brokerSendsBasicAuth` (`Authorization: Basic …`) |
| 9 | `.token(APIToken)` (`--token`) | `token`; `username`, `password` NULL | `brokerWithToken` | `brokerSendsTokenSelectorsPendingAndWIP` (`Authorization: Bearer …`) |
| 10 | `consumerTags: [VersionSelector]` (`--consumer-version-selectors <json>`, each) | `consumer_version_selectors` = one JSON object per selector, `JSONEncoder` with `.sortedKeys`, nil fields omitted | `brokerWithConsumerSelectors`, `VersionSelectorTests.*` | `brokerSendsTokenSelectorsPendingAndWIP` (body `consumerVersionSelectors`) |
| 11 | none | `consumer_version_tags` always empty | `exactBrokerPlan` | none |
| 12 | `includePending: true` (`--enable-pending true`) | `enable_pending` 1; nil or false: 0 | `brokerWithPendingPacts`, `brokerDefaultsToNoPendingPacts` | `brokerSendsBasicAuth` (`includePendingStatus` false) |
| 13 | `includeWIP` (`--enable-pending true`, `--include-wip-pacts-since YYYY-MM-dd`) | `enable_pending` 1 and `include_wip_pacts_since` = `yyyy-MM-dd` of the date in the current time zone (1.x's `YYYY` was the week-based year: fixed) | `brokerWithWIPPacts`, `WIPPactsTests.sinceDateIsSentAsADay`, `wipDayUsesTheCalendarYear` | `brokerSendsTokenSelectorsPendingAndWIP` (`includePendingStatus` true, `includeWipPactsSince`) |
| 14 | `WIPPacts.providerVersion` (`--provider-version`, when not publishing) | none: the core sends no provider version when it fetches pacts. Removed. | (1.x test deleted) | none |
| 15 | `publishResults` (`--publish`, `--provider-version v`) | `set_publish_options(v, build_url, tags, branch)` | `publishing`, `publishingWithoutTags` | none: publishing is asserted at the call level only (open question 6) |
| 16 | `VerificationResults.providerTags` (`--provider-tags a,b`) | `set_publish_options` `provider_tags` = [a, b] and `broker_source_with_selectors` `provider_tags` = [a, b] | `publishing` | `brokerSendsTokenSelectorsPendingAndWIP` (`providerVersionTags`) |
| 17 | new: `VerificationResults.providerBranch` | `set_publish_options` `provider_branch` and `broker_source_with_selectors` `provider_branch` | `publishingWithBranchAndBuildURL` | `brokerSendsTokenSelectorsPendingAndWIP` (`providerVersionBranch`) |
| 18 | new: `VerificationResults.buildURL` | `set_publish_options` `build_url` = `absoluteString` | `publishingWithBranchAndBuildURL` | none |
| 19 | `.noState` (`--filter-no-state true`) | `set_filter_info(NULL, NULL, 1)` | `filterNoState` | none |
| 20 | `.states(s)` (`--filter-state x`, each) | `set_filter_info(NULL, state, 0)`; one value as given, several as `(?:a)\|(?:b)` | `filterStates`, `filterOneStateIsPassedAsGiven` | `filtersByState`, `filtersByStateAlternation` |
| 21 | `.descriptions(d)` (`--filter-description x`, each) | `set_filter_info(description, NULL, 0)`, joined the same way | `filterDescriptions` | `filtersByDescriptions` |
| 22 | `.consumers(c)` (`--filter-consumer x`, each) | `set_consumer_filters([c…])` | `filterConsumers` | `filtersByConsumer` |
| 23 | `stateChangeURL` (`--state-change-url u`; CLI defaults: body, no teardown) | `set_provider_state(u.absoluteString, teardown 0, body 1)` | `stateChangeURL` | `postsProviderStateChanges` |
| 24 | `logLevel` (`--loglevel l`) | none: the core's log level is process-wide, from `PACT_LOG_LEVEL` (PR 4). Removed. | (1.x test deleted) | none |
| 25 | none (CLI default 5000 ms) | `set_verification_options(0, ms)`; `requestTimeout` default `.seconds(5)` | `requestTimeoutDefaultsToFiveSeconds`, `requestTimeoutIsInMilliseconds` | `slowProviderFailsAtTheRequestTimeout` |
| 26 | none | `set_coloured_output(0)`, and `pactffi_verifier_output(handle, 1)` | `exactFilePlan` | `VerifierExecutorTests.outputHasNoEscapeCodes`, `statusMismatchFails` |
| 27 | none | `set_no_pacts_is_error` not called: the core's default (no pacts is an error) | none | `emptyDirectoryFails` |
| 28 | none | `pactffi_verifier_new_for_application("PactSwift", PactSwiftVersion.current)` | not asserted (no observable effect without publishing) | none |
| 29 | none | Not called: `add_custom_header`, `set_follow_redirects`, `add_provider_transport`, `broker_source`, `pactffi_verifier_logs*` (open question 5) | `exactFilePlan`, `exactBrokerPlan` (no such call) | none |

**Call order** (asserted by `exactFilePlan` and `exactBrokerPlan`): `setProviderInfo`, the sources in the order given, `setFilterInfo` or `setConsumerFilters` (if any), `setProviderState` (if any), `setVerificationOptions`, `setPublishOptions` (if publishing), `setColouredOutput(false)`.

### 9.1 `Options.plan()` (`Options+Plan.swift`)

`package func plan() throws(VerificationError) -> VerifierPlan`. Validation rules, each with the exact `reason` text the tests assert:

| Rule | Condition | `reason` |
|---|---|---|
| V1 | `port` not in 1...65535 | `the provider port <port> is not in 1...65535` |
| V2 | `url` scheme is not `http` or `https` (case-insensitive; passed lower-cased) | `the provider URL must use http or https, not <scheme or "no scheme">` |
| V3 | `url` has no host, or has a query or fragment | `the provider URL needs a host and no query or fragment: <url>` |
| V4 | `url.port` is set and differs from `port` | `the provider URL's port <p> differs from the provider port <port>` |
| V5 | `.directories` with `Provider.name == nil` (drop if S9-D says directories are not filtered) | `verifying a directory needs Provider(name:): the Pact core verifies only the pacts for that provider` |
| V6 | broker source and `Provider.name` set and not equal to `providerName`; or `providerName` empty | `the provider name <name> differs from the broker's provider name <providerName>` / `the broker's provider name is empty` |
| V7 | `.files`, `.directories` or `.urls` with an empty array, or an empty string in it | `the <files/directories/urls> source is empty` / `the <files/directories> source contains an empty path` |
| V8 | a filter value is an empty string (an empty array keeps 1.x's "no filter") | `a filter value is empty` |
| V8b | only if S9-F shows filters are not regular expressions: more than one value | `the Pact core takes one <state/description> filter, got <n>` |
| V9 | publishing with an empty `providerVersion` (1.x skipped publishing silently) | `the provider version to publish is empty` |
| V10 | `requestTimeout` under 1 ms | `the request timeout must be at least 1 ms, got <duration>` |
| V11 | a selector fails to encode (cannot happen with these types; mapped anyway) | `consumer version selector <n> could not be encoded: <error>` |

Path rule for row 2: `url.path(percentEncoded: true)`, passed as NULL when it is `""` or `"/"`. Milliseconds: `let (s, a) = requestTimeout.components; ms = s * 1000 + a / 1_000_000_000_000_000`, computed with overflow checks (`multipliedReportingOverflow`); an overflow clamps to `UInt64(UInt.max)`.

Selector JSON: `let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]` and `String(decoding: data, as: UTF8.self)`. Slashes stay escaped (`\/`), as 1.x's default encoder wrote them.

Day text for row 13: `var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current`, then `String(format: "%04d-%02d-%02d", year, month, day)` from `dateComponents([.year, .month, .day], from:)`. No `DateFormatter`.

Filter join (rows 20, 21): `values.count == 1 ? values[0] : values.map { "(?:\($0))" }.joined(separator: "|")`. Each value is a regular expression, as the 1.x command line read it.

## 10. Linking and platforms: what the Mac proves

- macOS: `swift test` runs `PactSwiftVerifierTests` end to end.
- iOS simulator 27.2: the same tests through `-scheme PactSwift-Package`, and the report shows a `PactSwiftVerifierTests` run line (the `--expect-target` gate).
- iOS device: `xcodebuild build -scheme PactSwift-Package -destination generic/platform=iOS` builds both products. Physical devices get a build check only.
- Record in the PR body: "IOKit stays macOS-only: no iOS slice of the core references an IOKit symbol (llvm-nm), and the simulator run and device build pass without it."

## 11. The report and the failure message

### 11.1 Public report (`VerificationReport.swift`)

```swift
public struct VerificationReport: Sendable, Hashable {
  /// The verifier's text output, without ANSI escape codes.
  public let output: String
  /// One entry per verified interaction, in the core's order. Empty when the core returned no JSON report.
  public let interactions: [InteractionResult]
  public var passed: Bool { … }   // true when the run returned 0

  public struct InteractionResult: Sendable, Hashable {
    public let consumer: String?
    public let description: String
    public let providerStates: [String]
    public let passed: Bool
    public let pending: Bool
    /// One line per mismatch, or the error message, as the core wrote it. Empty when the interaction passed.
    public let mismatches: [String]
  }
}
```

`init(_ outcome: VerifierOutcome)` is `package`. It decodes `outcome.json` with private `Decodable` types. When the JSON is missing or does not decode, `interactions` is empty and nothing throws: the output text still carries the details.

### 11.2 Decoding (filled from S9-B)

Assumed shape, from the header (line 4770): top level `result`, `notices`, `output` (lines), `errors`, `pendingErrors`, `interactionResults`; each `interactionResults` entry has `consumer`, `provider`, `description`, `providerStates`, `result` (`OK` or `Error`), `pending`, `duration`, and `mismatch` when `Error`. A mismatch object is expected to be `{"type": "mismatches", "mismatches": [{ "type": …, "mismatch": "<text>", … }]}` or `{"type": "error", "message": "<text>"}`. Each `mismatches` line is the entry's `mismatch` text, or `"<type> at <path>"` when there is no text. `providerStates` entries may be objects with `name` or plain strings: decode both. The executor replaces these assumptions with the shape recorded in S9-B.

### 11.3 `VerificationError.description`

- `invalidOptions`: `invalid verification options: <reason>`.
- `verificationFailed(report)`: the first line is `provider verification failed: <f> of <n> interactions failed`, or `provider verification failed: the Pact core verified no interaction` when `interactions` is empty. Then one line per failed interaction: `- <consumer>: <description> (given <state>, <state>): <mismatch>; <mismatch>` (the `given` part only when there are states). Then a blank line, `Verifier output:` and the whole `output`. When both are empty: `provider verification failed and the Pact core returned no details; see the Pact core log on stderr (PACT_LOG_LEVEL)`.
- `coreFailure`: `the Pact core's verifier failed (code <code>): <message>`, or without the code part when nil.
- `cancelled`: `the verification was cancelled before it started`.
- `errorDescription` returns `description`.

## 12. Tests

All in the new target `Tests/PactSwiftVerifierTests/`, Swift Testing, `import Foundation`, `import PactSwiftVerifier`, `import Testing`, and `import PactFFI` where a test compares plan values. Ported tests use the 1.x name as display name (PR 5/8 convention): `@Test("testArgsWithConfiguredProvider") func providerURLAndPort() throws`. Suites are structs named after the 1.x class: `@Suite("ProviderVerifierOptions") struct OptionsPlanTests`. Every end-to-end suite has `.timeLimit(.minutes(1))`.

### 12.1 Why not the PactSwift mock server as the stub provider

It is zero code, but: it cannot serve a provider-state endpoint (the verifier's POST would be an unexpected request and the response a 500), it cannot act as a broker or serve a pact URL, it would make the verifier tests depend on the `PactSwift` product and on `PactCoreActor`, and its own verdict (expected requests) would add noise to every failure. The `NWListener` stub (section 13) serves all four roles, records every request, and runs the same on the simulator. The mock server is still used once, through `PactFFI`, to prove the two do not block each other (12.5).

### 12.2 Commit 3: model and plan tests (no core, no network)

`OptionsPlanTests.swift`, `PactBrokerTests.swift`, `VersionSelectorTests.swift`, `WIPPactsTests.swift`, `VerificationReportTests.swift`. Each 1.x `args.contains("--x\nv")` becomes `#expect(plan.calls.contains(<exact VerifierCall>))`, or a field check on the one call of that kind; each 1.x `XCTAssertFalse(args.contains(…))` becomes a check that no call or argument carries it. New tests (no 1.x counterpart):
- `exactFilePlan`: `Provider(url: http://127.0.0.1, port: 8080)`, `.files(["/a.json", "/b.json"])` → the whole list equals `[.setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 8080, path: nil), .addFileSource("/a.json"), .addFileSource("/b.json"), .setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: 5000), .setColouredOutput(false)]`.
- `exactBrokerPlan`: a broker with token, two selectors, `includePending: true`, WIP since 2024-12-30 (local noon), publish `("1.2.3", ["test"], "main", https://ci/1)`, state change URL and `.consumers(["Web"])` → the whole ordered list, written out literally in the test.
- `providerWithoutURL`, `requestTimeoutDefaultsToFiveSeconds`, `requestTimeoutIsInMilliseconds` (`.milliseconds(1500)` → 1500; `.seconds(2)` → 2000), `filterOneStateIsPassedAsGiven`, `publishingWithBranchAndBuildURL`, `wipDayUsesTheCalendarYear` (2024-12-30 at local noon → `"2024-12-30"`; a `YYYY` formatter would give 2025).
- One test per validation rule V1 to V10 (V8b only if active), each asserting `guard case .invalidOptions(let reason)` and the exact text.
- `VersionSelectorTests.encodingMatchesOneX`: for the four selectors of the 1.x tests, the 2.0 JSON and a plain `JSONEncoder()` encoding (1.x's) decode to equal `[String: SelectorValue]` dictionaries (a small `Decodable` enum of string or bool), and the 2.0 text equals the literal sorted form, for example `{"consumer":"Test-app","fallbackTag":"main","latest":true,"tag":"prod"}` and `{"latest":true,"tag":"test-tag"}`.
- `VerificationReportTests`: decode the two JSON documents recorded in S9-B (passing and status mismatch), committed as raw string literals in the test file; assert interaction count, `passed`, description, consumer, and a mismatch line; plus `malformedJSONFallsBackToTheOutput` and `missingJSONFallsBackToTheOutput`; plus `descriptionListsTheFailedInteraction` (built from the mismatch fixture) asserting the exact first two lines of 11.3. Check the fixtures for the word `unsafe` before committing.

### 12.3 Commit 4: end-to-end against the stub provider

`ProviderVerifierTests.swift` (three ported 1.x tests) and `VerificationTests.swift` (new). The pact texts come from `Pacts` (13.2). Expected values marked "S9" are filled from the spike results.
- `verifyReturnsTheReportOnSuccess` (1.x `testVerifyProviderReturnsSuccess`): file source, stub provider answers `{"id": 42, "name": "Ann"}` (different values, so the matchers are used) → returns a report with `passed`, one interaction `a request for user 1`, `passed == true`, consumer `VerifierTestConsumer`; the stub log has exactly one `GET /users/1`.
- `invalidOptionsThrowBeforeTheCore` (1.x `testVerifyProviderReturnsError`): `Provider(port: 0)` → `.invalidOptions(reason: "the provider port 0 is not in 1...65535")`.
- `failedVerificationThrowsWithTheMismatch` (1.x `testVerifyingProviderFailureTriggersCompletionBlock`): the stub answers 500 → `.verificationFailed(report)`; `report.passed == false`; the one interaction has `passed == false` and a mismatch line containing `500` (S9: the exact status text); `String(describing: error)` starts with `provider verification failed: 1 of 1 interactions failed` and its second line starts with `- VerifierTestConsumer: a request for user 1`.
- `bodyMismatchNamesThePath`: the stub answers `{"id": "one", "name": "Mary"}` → a mismatch line containing `$.id` (S9).
- `statusMismatchHasNoEscapeCodes`: the error description contains no `"\u{1B}["`.
- `verifiesADirectory`: directory with `user.json` (VerifierTestProvider) and `other.json` (provider `OtherProvider`, `GET /other`, which the stub answers 404) and `Provider(name: "VerifierTestProvider", …)` → passes, the report lists only `a request for user 1`, the stub never saw `/other`.
- `verifiesAPactFromAURL`: `.urls([stub/pacts/user.json])` → passes; the stub log has `GET /pacts/user.json` before `GET /users/1`.
- `emptyDirectoryFails`: an empty directory with a name → `.verificationFailed` with no interactions, and the description or output says no pacts were found (S9-E text).
- `postsProviderStateChanges`: the pact's interaction has state `user 1 exists` with params `{"id": 1}`; `stateChangeURL` is `stub/provider-states` → passes; the log's first request is the state change (S9-C: `POST /provider-states`, JSON body decoded to `state == "user 1 exists"`, `action == "setup"`, `params.id == 1`), then `GET /users/1`, and no request with `action == "teardown"`.
- `filtersByState`: three interactions (states `state A`, `state B`, none) and `.states(["state A"])` → exactly one result, `a request for user 1`.
- `filtersByStateAlternation`: `.states(["state A", "state B"])` → two results (skip this test entirely if V8b is active, and assert V8b instead in `OptionsPlanTests`).
- `filtersByDescriptions`: `.descriptions(["for user 1", "for user 3"])` → two results.
- `filtersByConsumer`: a directory with a ConsumerA pact and a ConsumerB pact for the same provider, `.consumers(["ConsumerA"])` → only ConsumerA's interaction.

### 12.4 Commit 5: broker request (`BrokerRequestTests.swift`)

The stub broker (`Pacts.broker()`, 13.2) answers `GET /` with a HAL index whose `pb:provider-pacts-for-verification` link points back at itself, and the `POST` with no pacts. Both tests expect a thrown `VerificationError` that is neither `.invalidOptions` nor `.cancelled` (no pacts), then assert the recorded requests:
- `brokerSendsTokenSelectorsPendingAndWIP`: token `test-token`; selectors `VersionSelector(tag: "prod", fallbackTag: "main", latest: true, consumer: "Test-app")` and `VersionSelector(tag: "v2.3.5", fallbackTag: "prod", latest: false, consumer: "Web-app")` (the 1.x test values); `includeWIP: WIPPacts(since: <2024-12-30 at local noon>)`; `publishResults: .init(providerVersion: "test-998877", providerTags: ["test", "unit"], providerBranch: "main")`. Assert: `GET /` has `authorization: Bearer test-token`; the broker's `providerName` is `VerifierTestProvider`, and the `POST` path is `/pacts/provider/VerifierTestProvider/for-verification` (as S9-I recorded it); its JSON body (decoded with a small `Decodable` struct) has the two selectors equal to the 1.x values, `includePendingStatus == true`, `includeWipPactsSince == "2024-12-30"`, `providerVersionTags == ["test", "unit"]`, `providerVersionBranch == "main"` (field names from S9-I).
- `brokerSendsBasicAuth`: `.auth(.init(username: "test-user", password: "test-pass"))`, no selectors, no pending, no WIP, no publishing → `authorization: Basic ` + `Data("test-user:test-pass".utf8).base64EncodedString()`; body `includePendingStatus == false` (or absent, per S9-I), no `includeWipPactsSince`, `consumerVersionSelectors` empty or absent (S9-I).

### 12.5 Commit 6: threading (`ThreadingTests.swift`)

- `mockServersRunDuringAVerification`: the stub holds its provider response on a `Gate` (13.4) and yields on an `AsyncStream` when the request arrives. `async let report = ProviderVerifier().verify(options:)` with `requestTimeout: .seconds(30)`. After the arrival, measure with `ContinuousClock` a full mock-server round trip through `PactFFI`: a `@PactCoreActor` helper creates `PactHandle(consumer: "verifier-tests", provider: "lock-probe", pactSwiftVersion: PactSwiftVersion.current)`, adds one `InteractionPayload` (`GET /probe` → 200), starts it, and the test then `await server.shutdown()`. Open the gate, await the report. `#expect(elapsed < .seconds(5), "a mock server waited \(elapsed) for a verification in flight")` and the report passed. If the core shared a lock, the round trip would wait for the 30 s request timeout and the test would fail, not hang.
- `parallelVerificationsAllPass`: four `verify` calls in a task group against one stub → all return passing reports; the stub log has four `GET /users/1`.
- `cancelledBeforeStartThrowsCancelled`: `let task = Task { try? await Task.sleep(for: .seconds(60)); return try await ProviderVerifier().verify(options: options) }; task.cancel()`; the result is a failure whose error is `VerificationError.cancelled`; the stub log is empty.
- `slowProviderFailsAtTheRequestTimeout`: `requestTimeout: .seconds(1)`, the stub sleeps 20 s before answering → `.verificationFailed` within 15 s of the call (`ContinuousClock`).

### 12.6 The 34 1.x tests

Paths: 1.x relative to `Tests/` at `v1-final`; 2.0 relative to `Tests/PactSwiftVerifierTests/`. 31 kept (rewritten), 3 deleted.

| # | 1.x file | 1.x test | 2.0 file | 2.0 test | Status, and the mapping row it asserts |
|---|---|---|---|---|---|
| 1 | `Model/PactBrokerTests.swift` | `testDoesNotSetPublishVerificationResults` | `PactBrokerTests.swift` | `brokerWithoutPublishing` | rewritten: broker URL and name, token, no `setPublishOptions`, no provider tags, pending 0, WIP NULL (rows 3, 7, 9, 12, 13, 15) |
| 2 | same | `testSetsPublishVerificationResultsDetails` | same | `publishingSetsVersionAndTags` | rewritten: `setPublishOptions` version and tags; pending 0, WIP NULL (rows 15, 16) |
| 3 | same | `testUsernamePasswordAuthOption` | same | `basicAuthGoesToTheBrokerSource` | rewritten (row 8) |
| 4 | same | `testPactBrokerSetsProviderTags` | same | `consumerSelectorsGoToTheBrokerSource` | rewritten: the selectors are the broker call's JSON (row 10) |
| 5 | `Model/ProviderVerifier+OptionsTests.swift` | `testArgsWithConfiguredProvider` | `OptionsPlanTests.swift` | `providerURLAndPort` | rewritten: scheme `https`, host `localhost`, port 1234 (rows 1, 2) |
| 6 | same | `testArgsWhenPactSourceIsDirectories` | same | `directorySource` | rewritten; `Provider` gains `name:` if V5 is active (rows 1, 5) |
| 7 | same | `testArgsWhenPactsSourceIsFiles` | same | `fileSources` | rewritten (rows 1, 4) |
| 8 | same | `testArgsWhenPactsSourceIsURLs` | same | `urlSource` | rewritten (rows 1, 6) |
| 9 | same | `testArgsWithStateChangeURL` | same | `stateChangeURL` | rewritten: also asserts teardown 0, body 1 (row 23) |
| 10 | same | `testArgsWithLogLevel` | | | deleted: `logLevel` is removed; the core's log level is process-wide (`PACT_LOG_LEVEL`) (row 24) |
| 11 | same | `testArgsWithFilterProviderStates` | same | `filterNoState` | rewritten (row 19) |
| 12 | same | `testArgsWithFilterStates` | same | `filterStates` | rewritten: one call, `(?:state A)\|(?:state B)` (row 20) |
| 13 | same | `testArgsWithFilterDescriptions` | same | `filterDescriptions` | rewritten (row 21) |
| 14 | same | `testArgsWithFilterConsumers` | same | `filterConsumers` | rewritten (row 22) |
| 15 | same | `testArgsWithPactBrokerUsingToken` | same | `brokerWithToken` | rewritten (rows 3, 7, 9) |
| 16 | same | `testArgsWithPactBrokerBasicAuth` | same | `brokerWithBasicAuth` | rewritten (row 8) |
| 17 | same | `testArgsPublishingVerification` | same | `publishing` | rewritten: also the broker call's provider tags (rows 15, 16) |
| 18 | same | `testArgsPublishingVerificationWithoutTags` | same | `publishingWithoutTags` | rewritten: empty tags in both calls (rows 15, 16) |
| 19 | same | `testArgsBrokerWithConsumerTags` | same | `brokerWithConsumerSelectors` | rewritten: exact sorted JSON of both selectors (row 10) |
| 20 | same | `testArgsBrokerWithPendingPacts` | same | `brokerWithPendingPacts` | rewritten (row 12) |
| 21 | same | `testArgsBrokerDefaultsNotIncludePendingPacts` | same | `brokerDefaultsToNoPendingPacts` | rewritten (row 12) |
| 22 | same | `testArgsBrokerDefaltsNotIncludeWIPPacts` | same | `brokerDefaultsToNoWIPPacts` | rewritten (rows 12, 13) |
| 23 | same | `testArgsBrokerIncludeWIPPacts` | same | `brokerWithWIPPacts` | rewritten: pending 1 and the day; the provider-version assertion is dropped (rows 13, 14) |
| 24 | `Model/VersionSelectorTests.swift` | `testVersionSelectorInitializes` | `VersionSelectorTests.swift` | `defaults` | rewritten: asserted through the JSON (`{"latest":true,"tag":"test-tag"}`) |
| 25 | same | `testVersionSelectorSetsFallbackTag` | same | `fallbackTag` | rewritten, through the JSON |
| 26 | same | `testVersionSelectorSetsLatest` | same | `latestFalse` | rewritten, through the JSON |
| 27 | same | `testVersionSelectorSetsConsumer` | same | `consumer` | rewritten, through the JSON |
| 28 | same | `testVersionSelectorJSONString` | same | `jsonString` | rewritten: the exact sorted text (row 10) |
| 29 | `Model/WIPPactsTests.swift` | `testWIPPactsInitializesWithDate` | `WIPPactsTests.swift` | `sinceDateIsSentAsADay` | rewritten: the day in the broker call (row 13) |
| 30 | same | `testWIPPactsInitializesWithProviderVersion` | | | deleted: `WIPPacts` has no provider version; the core sends none when it fetches pacts (row 14) |
| 31 | `Services/ProviderVerifierTests.swift` | `testVerifyProviderReturnsSuccess` | `ProviderVerifierTests.swift` | `verifyReturnsTheReportOnSuccess` | rewritten: a real verification against the stub, not a mock verifier |
| 32 | same | `testVerifyProviderReturnsError` | same | `invalidOptionsThrowBeforeTheCore` | rewritten: a thrown `invalidOptions`, not an `ErrorReporter` message |
| 33 | same | `testVerifyingProviderTriggersCompletionBlock` | | | deleted: there is no completion block; `verify` is `async` and returning is completion |
| 34 | same | `testVerifyingProviderFailureTriggersCompletionBlock` | same | `failedVerificationThrowsWithTheMismatch` | rewritten: the failure is thrown with the mismatch; the completion-block part is deleted with the block |

## 13. Test support (commit 4; the spike uses the same files)

### 13.1 `Support/StubServer.swift`

```swift
import Foundation
import Network

/// One HTTP request the stub received. Header names are lower case.
struct StubRequest: Sendable, Hashable {
  let method: String
  let path: String
  let headers: [String: String]
  let body: Data

  var text: String { String(decoding: body, as: UTF8.self) }

  /// The request at the start of `buffer`, or nil while bytes are missing. Needs `Content-Length` for a body.
  static func parse(_ buffer: Data) -> StubRequest? {
    guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
    let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
    var lines = head.components(separatedBy: "\r\n")
    let requestLine = lines.removeFirst().split(separator: " ")
    guard requestLine.count >= 2 else { return nil }
    var headers: [String: String] = [:]
    for line in lines {
      guard let colon = line.firstIndex(of: ":") else { continue }
      headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    let length = Int(headers["content-length"] ?? "0") ?? 0
    let body = buffer[end.upperBound...]
    guard body.count >= length else { return nil }
    return StubRequest(
      method: String(requestLine[0]), path: String(requestLine[1]), headers: headers, body: Data(body.prefix(length)))
  }
}

struct StubResponse: Sendable {
  var status: Int
  var headers: [String: String] = [:]
  var body = Data()

  static func json(_ status: Int, _ text: String, contentType: String = "application/json") -> StubResponse {
    StubResponse(status: status, headers: ["Content-Type": contentType], body: Data(text.utf8))
  }

  func serialized() -> Data {
    var head = "HTTP/1.1 \(status) Stub\r\n"
    for (name, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
    head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    return Data(head.utf8) + body
  }
}

actor StubLog {
  private(set) var requests: [StubRequest] = []
  func append(_ request: StubRequest) { requests.append(request) }
}

enum StubServerError: Error { case noPort, stopped }

/// An HTTP/1.1 server on 127.0.0.1 at a port the OS picks. Each connection serves one request and closes.
final class StubServer: Sendable {
  let port: UInt16
  let log: StubLog
  private let listener: NWListener

  private init(port: UInt16, log: StubLog, listener: NWListener) {
    self.port = port
    self.log = log
    self.listener = listener
  }

  var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

  static func start(_ handler: @escaping @Sendable (StubRequest) async -> StubResponse) async throws -> StubServer {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: parameters)
    let log = StubLog()
    let queue = DispatchQueue(label: "pactswift.tests.stub-server")
    let (states, stateUpdates) = AsyncStream.makeStream(of: NWListener.State.self)
    listener.stateUpdateHandler = { stateUpdates.yield($0) }
    listener.newConnectionHandler = { connection in
      connection.start(queue: queue)
      receive(on: connection, buffer: Data(), log: log, handler: handler)
    }
    listener.start(queue: queue)
    for await state in states {
      switch state {
      case .ready:
        stateUpdates.finish()
        guard let port = listener.port?.rawValue else { throw StubServerError.noPort }
        return StubServer(port: port, log: log, listener: listener)
      case .failed(let error):
        listener.cancel()
        throw error
      case .cancelled:
        throw StubServerError.stopped
      default:
        continue
      }
    }
    throw StubServerError.stopped
  }

  func stop() {
    listener.newConnectionHandler = nil
    listener.cancel()
  }
}

private func receive(
  on connection: NWConnection, buffer: Data, log: StubLog,
  handler: @escaping @Sendable (StubRequest) async -> StubResponse
) {
  connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
    var buffer = buffer
    if let data { buffer.append(data) }
    if let request = StubRequest.parse(buffer) {
      Task {
        await log.append(request)
        let response = await handler(request)
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in connection.cancel() })
      }
    } else if isComplete || error != nil {
      connection.cancel()
    } else {
      receive(on: connection, buffer: buffer, log: log, handler: handler)
    }
  }
}

/// Runs `body` with a stub server that `handler` answers, and stops the server when `body` returns or throws.
func withStubServer<T>(
  _ handler: @escaping @Sendable (StubRequest) async -> StubResponse,
  _ body: (StubServer) async throws -> T
) async throws -> T {
  let server = try await StubServer.start(handler)
  defer { server.stop() }
  return try await body(server)
}
```

The force-unwrap in `baseURL` is test code with a literal scheme and host; keep it or replace it with a `guard` and `preconditionFailure`. If S9-0 required the actor variant (4.4), the executor uses that variant here and records it.

### 13.2 `Support/Pacts.swift`

```swift
import Foundation

/// V3 pact files for the verifier tests, and the stub handlers that serve them.
enum Pacts {
  static let consumer = "VerifierTestConsumer"
  static let provider = "VerifierTestProvider"

  struct State: Sendable { var name: String; var paramsJSON: String? = nil }

  /// GET `path`, answered 200 with `{"id": <integer>, "name": <string>}` and `Content-Type: application/json`.
  struct Entry: Sendable {
    var description: String
    var states: [State] = []
    var path: String
  }

  static func pact(consumer: String = consumer, provider: String = provider, interactions: [Entry]) -> String {
    let body = interactions.map { entry in
      let states = entry.states.map { state in
        #"{"name": "\#(state.name)""# + (state.paramsJSON.map { #", "params": \#($0)"# } ?? "") + "}"
      }.joined(separator: ", ")
      return #"""
        {"description": "\#(entry.description)", "providerStates": [\#(states)],
         "request": {"method": "GET", "path": "\#(entry.path)"},
         "response": {"status": 200, "headers": {"Content-Type": "application/json"}, "body": {"id": 1, "name": "Mary"},
          "matchingRules": {"body": {"$.id": {"matchers": [{"match": "integer"}]}, "$.name": {"matchers": [{"match": "type"}]}}}}}
        """#
    }.joined(separator: ",\n")
    return #"""
      {"consumer": {"name": "\#(consumer)"}, "provider": {"name": "\#(provider)"},
       "interactions": [\#(body)],
       "metadata": {"pactSpecification": {"version": "3.0.0"}}}
      """#
  }

  static func user(consumer: String = consumer, provider: String = provider, states: [State] = []) -> String {
    pact(consumer: consumer, provider: provider,
         interactions: [Entry(description: "a request for user 1", states: states, path: "/users/1")])
  }

  static func write(_ text: String, named name: String, in directory: URL) throws -> URL {
    let url = directory.appending(path: name)
    try Data(text.utf8).write(to: url)
    return url
  }

  /// The provider: `GET /users/<n>` answers `status` with `body`; `POST /provider-states` answers 200 `{}`;
  /// `GET /pacts/user.json` serves `user()`; anything else 404.
  static func provider(status: Int = 200, body: String = #"{"id": 42, "name": "Ann"}"#)
    -> @Sendable (StubRequest) async -> StubResponse
  {
    { request in
      switch (request.method, request.path) {
      case ("GET", let path) where path.hasPrefix("/users/"): .json(status, body)
      case ("POST", "/provider-states"): .json(200, "{}")
      case ("GET", "/pacts/user.json"): .json(200, user())
      default: .json(404, #"{"error": "no route"}"#)
      }
    }
  }

  /// A Pact Broker with no pacts: the index links to the pacts-for-verification endpoint on the same host.
  static func broker() -> @Sendable (StubRequest) async -> StubResponse {
    { request in
      let host = request.headers["host"] ?? "127.0.0.1"
      switch request.method {
      case "GET" where request.path == "/":
        return .json(200, #"""
          {"_links": {"pb:provider-pacts-for-verification":
            {"href": "http://\#(host)/pacts/provider/{provider}/for-verification", "templated": true}}}
          """#, contentType: "application/hal+json")
      case "POST" where request.path.hasSuffix("/for-verification"):
        return .json(200, #"{"_embedded": {"pacts": []}}"#, contentType: "application/hal+json")
      default:
        return .json(404, "{}")
      }
    }
  }
}
```

### 13.3 `withTemporaryDirectory`

Copy the existing helper from `Tests/PactFFITests/TestSupport.swift` into `Support/TestSupport.swift` (test targets cannot share code).

### 13.4 `Support/Gate.swift`

```swift
/// Holds callers until `open()`. Callers after `open()` pass at once.
actor Gate {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    if isOpen { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func open() {
    isOpen = true
    for waiter in waiters { waiter.resume() }
    waiters = []
  }
}
```

## 14. CI (`.github/workflows/build.yml`, `Scripts/simulator-test-report`)

- **Commit 3:** in the steps "Build for testing on the iOS simulator", "Test on the iOS simulator" and "Build for an iOS device", replace `-scheme PactSwift` with `-scheme PactSwift-Package` (unless S9-L showed otherwise). The "List the schemes" step stays, so the log shows the names. Nothing else in the workflow changes in that commit. The commit body says why: a second product makes Xcode generate the package scheme, and the product scheme does not run every test target (S9-L).
- **Commit 7:** `Scripts/simulator-test-report` gains `--expect-target NAME` (repeatable, `action="append"`, default empty). For each name, the report needs at least one Swift Testing run line whose label (from `target_label`) equals the name; otherwise it adds the problem `the test output holds no Swift Testing run line for test target NAME (was it left out of the scheme?)`. The report prints one line `Expected test targets: A, B, C (all ran)` or names the missing ones. Update the module docstring. Tests in `Scripts/test-simulator-test-report`, after the last one: `test_33_an_expected_target_that_ran_passes` (outputs for two targets, both expected), `test_34_an_expected_target_with_no_run_line_fails` (one of two missing; exit 1; the message names it), `test_35_no_expected_target_keeps_the_old_gate`. `Run` gains an `expect_targets` input (default `[]`) passed as `args.expect_target`. In `build.yml`, the report call adds `--expect-target PactFFITests --expect-target PactSwiftTests --expect-target PactSwiftVerifierTests`.
- The macOS `swift test` step needs no change: SwiftPM always runs every test target of the package.

## 15. Docs (commit 8)

### 15.1 `Tests/MIGRATION-MAP.md`

Append at the end a section `## Provider verification (PR 9)`:
- One paragraph: the 34 tests of plan section 3 ("Ported, 34") reconcile to 31 kept (rewritten) and 3 deleted; 2.0 paths are relative to `Tests/PactSwiftVerifierTests/`; the plan tests assert the exact core call each option becomes, without the core, and the end-to-end tests check the core's behaviour against an in-process stub.
- The 34-row table of 12.6.
- `### Option mapping (L14)`: the table of section 9, including rows 14, 24, 27, 28, 29, so a reader sees exactly which option is asserted at the call level, which end to end, and which not at all.
- New tests with no 1.x test: list the test names of 12.2 to 12.5 and `PactFFITests/VerifierExecutorTests`, and the compile-failure fixture.
- `### Changed behaviour (PR 9)`: the bullets of 15.2.

### 15.2 Changed behaviour (bullets for MIGRATION-MAP; PR 11 copies them into `MIGRATION.md`)

- Provider verification is a separate product: depend on `PactSwiftVerifier` and `import PactSwiftVerifier`.
- `verify(options:)` is `async throws(VerificationError)` and returns a `VerificationReport`. The `file:`, `line:` and `completionBlock:` parameters and the `Result<Bool, VerificationError>` return are gone; the library never calls `XCTFail`.
- `VerificationError.error(String)` is replaced by `invalidOptions`, `verificationFailed(VerificationReport)`, `coreFailure` and `cancelled`.
- `Options(logLevel:)` and `Options.LogLevel` are removed: set `PACT_LOG_LEVEL` for the process.
- `Options(requestTimeout:)` is new (default 5 s, the 1.x command-line default).
- `Provider(name:url:port:)`: `name` is new. A `.directories` source needs it, because the core verifies only that provider's pacts. `url` is split into scheme, host and base path (1.x passed the whole URL as a host name, which the command line did not accept as such). A URL with another port, a query or a fragment is rejected.
- `PactBroker.Either<SimpleAuth, APIToken>` is `PactBroker.Authentication`; the cases `.auth` and `.token` are unchanged.
- `PactBroker.VerificationResults(providerBranch:buildURL:)` are new. The provider tags and branch are also sent when fetching pacts, as the 1.x command line did with `--provider-tags`.
- `WIPPacts(since:providerVersion:)` is `WIPPacts(since:)`. The WIP day is the calendar year (`yyyy-MM-dd`); 1.x used the week-based year, which gave the wrong year in the last days of December.
- Every broker source uses the core's pacts-for-verification request (with selectors when given). Without selectors, the broker applies its own default selection.
- Publishing with an empty provider version throws; 1.x skipped publishing silently.
- Several `.states` or `.descriptions` values are one regular-expression alternation (`(?:a)|(?:b)`): an interaction is verified when any of them matches. (If V8b is active instead: more than one value throws.)
- Options are validated before the core runs: see the reasons in the DocC of `Options`.

### 15.3 Hand-over to PR 11 (renames for `MIGRATION.md`; do not write `MIGRATION.md` here)

| 1.x | 2.0 |
|---|---|
| `import PactSwift` for the verifier | `import PactSwiftVerifier`, product `PactSwiftVerifier` |
| `final class ProviderVerifier` | `struct ProviderVerifier: Sendable` |
| `verify(options:file:line:completionBlock:) -> Result<Bool, VerificationError>` | `try await verify(options:) -> VerificationReport` |
| `ProviderVerifier.VerificationError.error(String)` | `.invalidOptions(reason:)`, `.verificationFailed(_:)`, `.coreFailure(code:message:)`, `.cancelled` |
| `Options(provider:pactsSource:filter:stateChangeURL:logLevel:)` | `Options(provider:pactsSource:filter:stateChangeURL:requestTimeout:)` |
| `Options.LogLevel` | removed (`PACT_LOG_LEVEL`) |
| `Provider(url:port:)` | `Provider(name:url:port:)` |
| `PactBroker.Either<SimpleAuth, APIToken>` | `PactBroker.Authentication` |
| `VerificationResults(providerVersion:providerTags:)` | `VerificationResults(providerVersion:providerTags:providerBranch:buildURL:)` |
| `WIPPacts(since:providerVersion:)` | `WIPPacts(since:)` |
| `ErrorReportable` / `ErrorReporter` injection | removed (errors are thrown) |
| `VersionSelector` | unchanged, now also `Sendable` and `Hashable` |

Also for PR 11 (plan section 7): the verifier's XCTest-coupled API (file and line) is gone, and the Objective-C, Linux, tvOS and Carthage notes apply to the verifier too.

### 15.4 `CHANGELOG.md`

Add one bullet to `# 2.0.0 (unreleased)`, after the executor bullet: `* Provider verification is the separate PactSwiftVerifier product. ProviderVerifier().verify(options:) is async, throws VerificationError and returns a VerificationReport; it drives the Pact core's verifier directly, on an executor of its own.` (with backticks around the code names, matching the existing bullets).

## 16. Commit plan

Each commit builds (`swift build --build-tests`) and passes `swift test`, the simulator run and the device build on its own.

1. **`refactor: Keep the PactSwift version in PactFFI`**: `Sources/PactFFI/PactSwiftVersion.swift` (new), `Sources/PactSwift/PactSwift.swift`, `Tests/PactSwiftTests/Pact/RunTests.swift` (one import). After it: everything as on `main`.
2. **`feat(ffi): Run the Pact core's provider verifier`**: `Sources/PactFFI/{VerifierPlan,VerifierExecutor}.swift` (new), `CString.swift`, `FFIError.swift`, `Tests/PactFFITests/VerifierExecutorTests.swift` (new), `Tests/CompileFailures/VerifierExecuteOffTheExecutor.swift` (new). After it: `check-compile-failures` passes with the new fixture; `check-unsafe` passes.
3. **`feat: Add the PactSwiftVerifier product`**: `Package.swift`, `Sources/PactSwiftVerifier/*` (nine files), `Tests/PactSwiftVerifierTests/{OptionsPlanTests,PactBrokerTests,VersionSelectorTests,WIPPactsTests,VerificationReportTests}.swift`, `.github/workflows/build.yml` (scheme). After it: the iOS steps run all three test targets under `PactSwift-Package`.
4. **`test: Verify pact files against a stub provider`**: `Tests/PactSwiftVerifierTests/Support/{StubServer,Pacts,Gate,TestSupport}.swift`, `ProviderVerifierTests.swift`, `VerificationTests.swift`.
5. **`test: Check the broker request the verifier sends`**: `BrokerRequestTests.swift`.
6. **`test: Check that verifications run beside mock servers`**: `ThreadingTests.swift`.
7. **`ci: Fail the simulator run when a test target did not run`**: `Scripts/simulator-test-report`, `Scripts/test-simulator-test-report`, `.github/workflows/build.yml`.
8. **`docs: Map the 1.x verifier tests and options`**: `Tests/MIGRATION-MAP.md`, `CHANGELOG.md`.

`Gate.swift` is added in commit 4 with the rest of the support folder; commit 6 is its first user (Swift does not warn about an unused type).

## 17. Acceptance criteria

1. `Package.swift` has the products `PactSwift` and `PactSwiftVerifier`; `PactSwiftVerifier` depends on `PactFFI` only and has no linker settings.
2. A local pact file verifies against the stub provider on macOS and the iOS 27.2 simulator (`verifyReturnsTheReportOnSuccess`), and a status mismatch fails with a description that names the interaction and the mismatch (`failedVerificationThrowsWithTheMismatch`).
3. Every row of section 9 marked with a plan test is asserted by that test; every row marked with an end-to-end test is checked by it; rows 14, 24 and 28 say why they are not.
4. The 34 1.x tests are each mapped in MIGRATION-MAP: 31 rewritten, 3 deleted with a reason.
5. `grep -rnE '^[[:space:]]*(@[A-Za-z_]+ )*((public|package|internal) )?import (XCTest|Testing)\b' Sources` prints nothing (comments may mention the runners).
6. `Scripts/check-unsafe` passes; `grep -rn 'unsafe' Sources/PactSwiftVerifier Tests/PactSwiftVerifierTests` prints nothing.
7. No `DispatchSemaphore`, `.sync(`, `assumeIsolated`, `nonisolated(unsafe)`, `NSLock`, `Mutex`, `os_unfair_lock` in the diff: `git diff origin/main -- Sources Tests | grep -nE 'DispatchSemaphore|\.sync\(|assumeIsolated|nonisolated\(unsafe\)|NSLock|Mutex|os_unfair_lock'` prints nothing.
8. `check-compile-failures` reports `VerifierExecuteOffTheExecutor` does not compile.
9. The simulator report lists run lines for `PactFFITests`, `PactSwiftTests` and `PactSwiftVerifierTests`, and the `--expect-target` gate passes.
10. `xcodebuild build -scheme PactSwift-Package -destination generic/platform=iOS` succeeds with warnings as errors.
11. CI is green on the head and on every commit run on the Mac (section 18 step 2).
12. The PR body states the linking result, the threading decision and the changed behaviour, with no Claude or session links.

## 18. Mac verification (orchestrator, Xcode 27.2)

Step 1, at the head of the branch:

```bash
cd <clone> && git fetch && git checkout feat/provider-verifier && git clean -fdx -e build
sudo xcode-select -s /Applications/Xcode_27.2.app && xcodebuild -version
Scripts/check-upcoming-features && Scripts/check-unsafe
swift build --build-tests 2>&1 | tee build.log; ! grep -n 'warning:' build.log
swift test 2>&1 | tee test.log; grep -E 'Test run with [0-9]+ tests' test.log
grep -E 'Suite "(ProviderVerifier|ProviderVerifierOptions|PactBroker|VersionSelector|WIPPacts)"' test.log | head
Scripts/check-compile-failures
UDID="$(Scripts/ci-simulator 'iOS 27.2')"; xcrun simctl boot "$UDID" || true; xcrun simctl bootstatus "$UDID" -b
xcodebuild -list
xcodebuild build-for-testing -scheme PactSwift-Package -destination "id=$UDID" \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
rm -rf /tmp/pr9.xcresult /tmp/pr9-diag
xcodebuild test-without-building -scheme PactSwift-Package -destination "id=$UDID" -resultBundlePath /tmp/pr9.xcresult \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet 2>&1 | tee /tmp/pr9-sim.log; echo "status ${PIPESTATUS[0]}"
xcrun xcresulttool get test-results summary --path /tmp/pr9.xcresult --format json > /tmp/pr9-summary.json
xcrun xcresulttool export diagnostics --path /tmp/pr9.xcresult --output-path /tmp/pr9-diag
python3 -I Scripts/simulator-test-report --status 0 --bundle /tmp/pr9.xcresult --summary /tmp/pr9-summary.json \
  --log /tmp/pr9-sim.log --diagnostics /tmp/pr9-diag \
  --expect-target PactFFITests --expect-target PactSwiftTests --expect-target PactSwiftVerifierTests
xcodebuild build -scheme PactSwift-Package -destination generic/platform=iOS \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
python3 -I Scripts/test-simulator-test-report
```

Step 2, every commit on its own (macOS): `git rebase --exec 'swift build --build-tests && swift test && Scripts/check-unsafe' origin/main` on a local copy of the branch (never pushed). Commit 3 alone also gets the simulator steps of step 1 without `--expect-target` (commit 7 adds the flag).

Step 3, flakiness: `for i in $(seq 1 20); do swift test --filter PactSwiftVerifierTests || break; done` and five simulator runs of `-only-testing:PactSwiftVerifierTests`. All must pass. Record the slowest run time of `ThreadingTests`.

Step 4, mutations. Each on a throwaway local commit, never pushed; each must turn the named test red (macOS `swift test --filter`), then revert:

| # | Mutation | Must fail |
|---|---|---|
| M1 | In `apply`, pass `enable_pending` as `0` always | `brokerSendsTokenSelectorsPendingAndWIP` |
| M2 | Day text with a `DateFormatter` using `YYYY-MM-dd` | `wipDayUsesTheCalendarYear` |
| M3 | `.setProviderState(…, body: false)` in `plan()` | `stateChangeURL`, `postsProviderStateChanges` |
| M4 | `.setColouredOutput(true)` and `pactffi_verifier_output(handle, 0)` | `outputHasNoEscapeCodes`, `statusMismatchHasNoEscapeCodes` |
| M5 | Make `VerifierExecutor.unownedExecutor` return `PactCoreActor.queue.asUnownedSerialExecutor()` | `mockServersRunDuringAVerification` (the mock server waits behind the verification) |
| M6 | Drop `.sortedKeys` | `jsonString`, `brokerWithConsumerSelectors`, `exactBrokerPlan` |
| M7 | Map `execute` code 1 to success | `failedVerificationThrowsWithTheMismatch`, `bodyMismatchNamesThePath` |
| M8 | Swap token and username in the broker case of `apply` | `brokerSendsTokenSelectorsPendingAndWIP` (`Authorization`) |
| M9 | Omit `.setConsumerFilters` from `plan()` | `filterConsumers`, `filtersByConsumer` |
| M10 | Pass `nil` (not the dummy pointer) for empty arrays in `withCStringArray` | none expected if the core checks NULL: record the result (S9-I); if `emptyArraysAreAccepted` crashes, the guard is proven necessary |
| M11 | Remove the `Task.isCancelled` check | `cancelledBeforeStartThrowsCancelled` |
| M12 | In `build.yml`, set the simulator scheme back to `PactSwift` (run the step 1 simulator commands with it) | the `--expect-target` gate names `PactSwiftVerifierTests` missing (if S9-L showed the product scheme drops it) |
| M13 | Join filters with `|` without `(?:…)` | `filterStates` |
| M14 | Let `plan()` accept port 0 | `invalidOptionsThrowBeforeTheCore` |

Record every result (red or not, with the failing test names) in the PR's verification comment.

## 19. Risks

- **Verifier JSON shape.** The decoding is written against the header's description until S9-B; a later core changes it silently. Mitigation: fixtures from the real core, a fallback to the output text, and `failedVerificationThrowsWithTheMismatch` asserts on decoded fields end to end.
- **Directory filtering and filter semantics** are core behaviour this brief infers from the header (S9-D, S9-F). The decision table covers both outcomes.
- **Network types and Swift 6** (S9-0). If `NWConnection` cannot cross into a `Task`, the stub needs another design, and the owner decides.
- **Thread use.** Each verification blocks one GCD thread and starts a tokio runtime with its own workers. Many parallel verifications in one process cost many threads. Documented; the parallel test uses four.
- **Scheme names** (S9-L). A wrong scheme drops a test target silently on iOS; the `--expect-target` gate closes that.
- **The `--expect-target` gate depends on the diagnostics export.** A missing export now fails the step where it only warned before. Accepted: a run whose output cannot be read is not evidence.
- **Proxies.** The core reads system proxy settings (SystemConfiguration). A proxy that does not exempt 127.0.0.1 would break the end-to-end tests. Hosted runners have none; record it if the Mac does.
- **`localhost` default host.** Without `Provider.url`, the core calls `localhost`, which may resolve to `::1` first; a provider listening on 127.0.0.1 only can then be unreachable. Same as 1.x; DocC on `Provider` says to pass `http://127.0.0.1` for such a provider.
- **The verifier prints.** The core may print verification output to stdout as well; test logs get longer.
- **#30 conflicts.** Small and textual (6.1, 6.5); the rebase rule in Step 0b applies.
- **iOS 17 floor.** Tested only on the iOS 27.2 runtime, as for the rest of the package.
- **Time-based tests** (`slowProviderFailsAtTheRequestTimeout`, `mockServersRunDuringAVerification`) use bounds 3 to 15 times the expected time. If either flakes in step 3, stop and report instead of widening the bound.

## 20. Open questions for nmcc24 (the executor proceeds on the defaults)

1. **Failure reporting.** Throw `VerificationError` at the test's `try await` (default), or record a Swift Testing issue? Default: throw, as `Pact.run` does; `Issue.record` would make the product link Testing, which apps cannot.
2. **`logLevel`.** Remove it (default), or keep it as a deprecated no-op for one release? Default: remove; the log level is process-wide.
3. **`WIPPacts.providerVersion`.** Remove it (default), or keep a deprecated initialiser that ignores it? Default: remove; the core has no such argument.
4. **Provider tags and branch without publishing.** Send them only from `VerificationResults` (default, 1.x parity), or add `providerTags`/`providerBranch` to `PactBroker` for pending and WIP calculations without publishing? Default: 1.x parity; a later PR can add them.
5. **Options 1.x never had.** Custom headers (`add_custom_header`), disabling TLS verification, following redirects, plugin transports: leave out of PR 9 (default) or add now? Default: leave out; PR 9 is a port.
6. **Publishing end to end.** Assert publishing at the call level only (default), or extend the stub broker to accept a published result? Default: call level; a stub broker for publishing needs a pact with HAL links and three more routes.
7. **Empty publish version.** Throw (default) or skip publishing silently as 1.x did? Default: throw.
8. **Several filter values.** One regex alternation (default) or reject more than one value? Default: alternation, if S9-F confirms the filters are regular expressions.
9. **Executor per verification** (default) or one shared serial queue for all verifications in a process? Default: per verification, unless S9-H shows interference.
10. **`--expect-target` gate** in the simulator report (default: add it in commit 7)? It turns a missing diagnostics export into a failure.
11. **Moving `PactSwiftVersion` into `PactFFI`** (default), or giving the verifier its own constant? Default: move it; one line for PR 11's release script to own.
12. **Blocks ready:** none of the above blocks marking the PR ready; an answer that differs from a default becomes a `fixup!` commit before merge.
