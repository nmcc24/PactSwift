import Foundation
@testable import PactFFI
import Testing

private struct UserReply: Decodable, Equatable {
  var id: Int
  var name: String
}

private let updateUser = InteractionPayload(
  description: "update a user",
  providerStates: [ProviderStatePayload(name: "a user exists", paramsJSON: #"{"id":42}"#)],
  request: RequestPayload(
    method: "POST",
    path: #"{"pact:matcher:type":"regex","regex":"/users/\\d+","value":"/users/1"}"#,
    query: [
      ParameterPayload(
        name: "active",
        values: [#"{"pact:matcher:type":"regex","regex":"true|false","value":"false"}"#]
      )
    ],
    headers: [
      ParameterPayload(
        name: "X-Request-Id",
        values: [#"{"pact:matcher:type":"regex","regex":"\\d+","value":"1"}"#]
      )
    ],
    body: BodyPayload(
      contentType: "application/json",
      contents: #"{"name":{"pact:matcher:type":"type","value":"Mary"},"age":{"pact:matcher:type":"integer","value":30}}"#
    )
  ),
  response: ResponsePayload(
    status: 201,
    headers: [ParameterPayload(name: "X-Result", values: ["ok"])],
    body: BodyPayload(
      contentType: "application/json",
      contents: #"{"id":{"pact:matcher:type":"integer","value":42},"name":{"pact:matcher:type":"type","value":"Mary"}}"#
    )
  )
)

@PactCoreActor @Test(.timeLimit(.minutes(2))) func servesAndVerifiesIntegrationJSON() async throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(updateUser)
  let server = try handle.start(tls: false)
  let port = server.port

  // Not the examples, but matching the rules.
  let reply = try await send(
    request(
      "POST",
      "http://127.0.0.1:\(port)/users/42?active=true",
      headers: ["Content-Type": "application/json", "X-Request-Id": "42"],
      body: #"{"name":"Bob","age":31}"#
    )
  )
  let user = try JSONDecoder().decode(UserReply.self, from: reply.body)

  // The server is used after the network call, or it would be cleaned up early.
  let mismatches = try await server.mismatches()
  let matched = await server.allRequestsMatched
  #expect(reply.status == 201)
  #expect(user == UserReply(id: 42, name: "Mary"))
  #expect(mismatches.isEmpty)
  #expect(matched)
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func writesThePactFileWithMetadata() async throws {
  try await withTemporaryDirectory { directory in
    let first = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    try first.add(updateUser)
    let firstServer = try first.start(tls: false)
    try await firstServer.writePact(to: directory.path)

    let file = directory.appending(path: "web-users.json")
    let written = try readJSON(at: file)
    #expect(written["metadata"]?["pactSwift"]?["version"] == .string(testPactSwiftVersion))
    #expect(written["metadata"]?["pactSpecification"]?["version"] == .string("3.0.0"))
    #expect(written["interactions"]?.elementCount == 1)
    let interaction = written["interactions"]?[0]
    #expect(interaction?["providerStates"]?[0]?["name"] == .string("a user exists"))
    #expect(interaction?["providerStates"]?[0]?["params"]?["id"] == .number(42))
    #expect(interaction?["request"]?["matchingRules"]?["path"] != nil)
    #expect(interaction?["request"]?["matchingRules"]?["query"] != nil)
    #expect(interaction?["request"]?["matchingRules"]?["header"] != nil)
    #expect(interaction?["request"]?["matchingRules"]?["body"] != nil)
    #expect(interaction?["response"]?["matchingRules"]?["body"] != nil)

    // A second handle for the same pair merges into the file.
    let second = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    try second.add(simpleInteraction("a ping"))
    let secondServer = try second.start(tls: false)
    try await secondServer.writePact(to: directory.path)
    let merged = try readJSON(at: file)
    #expect(merged["interactions"]?.elementCount == 2)
    #expect(merged["metadata"]?["pactSwift"]?["version"] == .string(testPactSwiftVersion))
    _ = (firstServer.port, secondServer.port)
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func writeFailureCarriesCode() async throws {
  try await withTemporaryDirectory { directory in
    // A regular file where the directory should be.
    let blocker = directory.appending(path: "not-a-directory")
    try Data("x".utf8).write(to: blocker)

    let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    try handle.add(simpleInteraction("a ping"))
    let server = try handle.start(tls: false)
    do throws(FFIError) {
      try await server.writePact(to: blocker.path)
      Issue.record("writing into a regular file should fail")
    } catch {
      guard case .pactFileWriteFailed(let code, let reason, let message) = error else {
        Issue.record("unexpected error \(error)")
        return
      }
      #expect(code == 2)
      #expect(reason == .notWritten)
      #expect(!message.isEmpty)
      #expect(error.code == 2)
      #expect(error.description.contains("code 2"))
    }
    _ = server.port
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2)), arguments: 0..<50)
func bindsAnEphemeralLoopbackPort(_ index: Int) throws {
  let handle = try PactHandle(consumer: "web-\(index)", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("a ping"))
  let server = try handle.start(tls: false)
  let port = server.port
  let isTLS = server.tls
  #expect((49152...65535).contains(port), "port \(port) is outside the ephemeral range")
  #expect(!(4000...5999).contains(port))
  #expect(!isTLS)
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func servesOverHTTPS() async throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(
    InteractionPayload(
      description: "a secure ping",
      request: RequestPayload(method: "GET", path: "/secure"),
      response: ResponsePayload(
        status: 200,
        body: BodyPayload(contentType: "application/json", contents: #"{"id":7,"name":"Kim"}"#)
      )
    )
  )
  let server = try handle.start(tls: true)
  let port = server.port
  let reply = try await send(request("GET", "https://127.0.0.1:\(port)/secure"), trustingLoopback: true)
  let user = try JSONDecoder().decode(UserReply.self, from: reply.body)

  let mismatches = try await server.mismatches()
  let matched = await server.allRequestsMatched
  let isTLS = server.tls
  #expect(reply.status == 200)
  #expect(user == UserReply(id: 7, name: "Kim"))
  #expect(mismatches.isEmpty)
  #expect(matched)
  #expect(isTLS)
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func reportsParsedMismatches() async throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("list users", path: "/users"))
  try handle.add(
    InteractionPayload(
      description: "create a user",
      request: RequestPayload(
        method: "POST",
        path: "/users",
        body: BodyPayload(
          contentType: "application/json",
          contents: #"{"name":{"pact:matcher:type":"equality","value":"Mary"}}"#
        )
      ),
      response: ResponsePayload(status: 201)
    )
  )
  let server = try handle.start(tls: false)
  let port = server.port

  let notFound = try await send(request("GET", "http://127.0.0.1:\(port)/other"))
  let wrongBody = try await send(
    request(
      "POST",
      "http://127.0.0.1:\(port)/users",
      headers: ["Content-Type": "application/json"],
      body: #"{"name":"Bob"}"#
    )
  )

  let mismatches = try await server.mismatches()
  let matched = await server.allRequestsMatched
  #expect(notFound.status == 500)
  #expect(wrongBody.status == 500)
  #expect(!matched)

  let unexpected = mismatches.first { $0.kind == .requestNotFound }
  #expect(unexpected?.method == "GET")
  #expect(unexpected?.path == "/other")

  let missing = mismatches.first { $0.kind == .missingRequest && $0.path == "/users" && $0.method == "GET" }
  #expect(missing != nil)

  let wrong = mismatches.first { $0.kind == .requestMismatch }
  #expect(wrong?.method == "POST")
  let body = wrong?.details.first { $0.type == "BodyMismatch" }
  #expect(body?.path == "$.name")
  // The core renders a body value as JSON text, so the string value carries its quotes.
  #expect(body?.expected == "\"Mary\"")
  #expect(body?.actual == "\"Bob\"")
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func startFailureCarriesCodeAndMessage() throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("a ping"))
  do throws(FFIError) {
    _ = try handle.start(address: "not-an-address", port: 0, transport: "http")
    Issue.record("an invalid address should not start a server")
  } catch {
    guard case .serverStartFailed(let code, let reason, let message, _) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(code == -5)
    #expect(reason == .invalidAddress)
    #expect(!message.isEmpty)
    #expect(error.code == -5)
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func startOnABoundPortFails() throws {
  let first = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try first.add(simpleInteraction("a ping"))
  let a = try first.start(tls: false)
  let boundPort = a.port

  let second = try PactHandle(consumer: "web", provider: "other", pactSwiftVersion: testPactSwiftVersion)
  try second.add(simpleInteraction("a ping"))
  do throws(FFIError) {
    _ = try second.start(address: "127.0.0.1", port: boundPort, transport: "http")
    Issue.record("a second server on a bound port should not start")
  } catch {
    guard case .serverStartFailed(let code, let reason, let message, let coreReason) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(code == -3)
    #expect(reason == .couldNotStart)
    #expect(!message.isEmpty)
    // Unconditional: this is what catches a core upgrade that changes the marker text, or a logger that was
    // installed before PactSwift's.
    #expect(PactLogging.installation.applyStatus == 0)
    #expect(coreReason?.contains("Address already in use") == true, "\(String(describing: coreReason))")
  }
  // Keeps the first server alive until here.
  let stillBound = a.port
  #expect(stillBound == boundPort)
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func shutdownFreesServerAndHandle() async throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  let started = handle.raw
  #expect(FFIProbe.handleExists(started))
  try handle.add(simpleInteraction("a ping"))
  let server = try handle.start(tls: false)
  let port = server.port
  let pact = server.pact
  #expect(FFIProbe.isRegistered(port: port))
  _ = try await server.mismatches()
  // The report is taken in the cleanup's own job, before another server can reuse the port or the handle.
  let watch = CleanupWatch.watch(port: port)
  await server.shutdown()
  let report = watch.report
  #expect(report?.path == .shutdown, "shutdown() returned before its cleanup ran: \(String(describing: report))")
  #expect(report?.stillRegistered == false, "the core still knew the mock server after its cleanup")
  #expect(report?.handleFreed == true, "the core still knew the pact handle after its cleanup")
  #expect(pact == started)
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func failedStartFreesTheHandle() throws {
  var failed: UInt16 = 0
  do {
    let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    failed = handle.raw
    try handle.add(simpleInteraction("a ping"))
    do throws(FFIError) {
      _ = try handle.start(address: "not-an-address", port: 0, transport: "http")
    } catch {
      #expect(error.code == -5)
    }
  }
  #expect(!FFIProbe.handleExists(failed))
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func invalidProviderStateParams() throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  let interaction = InteractionPayload(
    description: "bad state",
    providerStates: [ProviderStatePayload(name: "a user exists", paramsJSON: "{")],
    request: RequestPayload(method: "GET", path: "/ping"),
    response: ResponsePayload(status: 200)
  )
  do throws(FFIError) {
    try handle.add(interaction)
    Issue.record("invalid parameters JSON should be rejected")
  } catch {
    guard case .invalidProviderStateParameters(let name, let message) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(name == "bad state")
    #expect(!message.isEmpty)
  }
}

// The core replaces an interaction that has the same description. The next layer must reject
// duplicates before it calls the core.
@PactCoreActor @Test(.timeLimit(.minutes(2))) func duplicateDescriptionReplaces() async throws {
  try await withTemporaryDirectory { directory in
    let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    try handle.add(simpleInteraction("a ping", path: "/first"))
    try handle.add(simpleInteraction("a ping", path: "/second"))
    let server = try handle.start(tls: false)
    try await server.writePact(to: directory.path)
    let written = try readJSON(at: directory.appending(path: "web-users.json"))
    #expect(written["interactions"]?.elementCount == 1)
    #expect(written["interactions"]?[0]?["request"]?["path"] == .string("/second"))
    _ = server.port
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func startHandsTheHandleToTheServer() throws {
  // start consumes the handle without running its deinit, so the core still has the pact
  // and the server owns it. The negative half (no add after start) is Scripts/check-compile-failures.
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  let raw = handle.raw
  try handle.add(simpleInteraction("a ping"))
  let server = try handle.start(tls: false)
  let pact = server.pact
  #expect(pact == raw)
  #expect(FFIProbe.handleExists(raw))
  _ = server.port
}

@Test(.timeLimit(.minutes(2))) func loggingBootstrapIsIdempotent() async {
  await withTaskGroup(of: Void.self) { group in
    for _ in 0..<10 {
      group.addTask { PactLogging.bootstrap() }
    }
  }
  PactLogging.bootstrap()
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func writesByPort() async throws {
  try await withTemporaryDirectory { directory in
    let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    try handle.add(simpleInteraction("a ping"))
    let server = try handle.start(tls: false)
    try RunningServer.writePact(port: server.port, to: directory.path)

    let written = try readJSON(at: directory.appending(path: "web-users.json"))
    #expect(written["interactions"]?.elementCount == 1)
    // The server is used after the write, so it is alive during it. The ping was never sent, so the
    // server reports it as missing.
    let mismatches = try await server.mismatches()
    #expect(mismatches.count == 1)
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func writeByUnknownPortFails() async throws {
  try await withTemporaryDirectory { directory in
    do throws(FFIError) {
      try RunningServer.writePact(port: 1, to: directory.path)
      Issue.record("writing for a port without a mock server should fail")
    } catch {
      guard case .pactFileWriteFailed(let code, let reason, _) = error else {
        Issue.record("unexpected error \(error)")
        return
      }
      #expect(code == 3)
      #expect(reason == .serverNotFound)
    }
  }
}

// The core's last-error slot empties when it is read, so a message is read once, and an older message left in the
// slot neither hides nor replaces the message of the failing call.
@PactCoreActor @Test(.timeLimit(.minutes(2))) func coreMessageIsReadOnce() throws {
  FFIProbe.leaveUnreadCoreError(invalidJSON: "{")
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  let interaction = InteractionPayload(
    description: "bad state",
    providerStates: [ProviderStatePayload(name: "a user exists", paramsJSON: "{")],
    request: RequestPayload(method: "GET", path: "/ping"),
    response: ResponsePayload(status: 200)
  )
  do throws(FFIError) {
    try handle.add(interaction)
    Issue.record("invalid parameters JSON should be rejected")
  } catch {
    guard case .invalidProviderStateParameters(_, let message) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    // The same parse error as the stale message: it is still reported.
    #expect(message.hasPrefix("the parameters are not valid JSON: "), "\(message)")
  }
  #expect(FFIError.coreMessage() == nil, "the failure read the slot, which empties it")
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func staleCoreMessageIsNotReported() async throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("a ping"))
  let server = try handle.start(tls: false)
  // No await between the stale message and the write: the slot is thread-local.
  FFIProbe.leaveUnreadCoreError(invalidJSON: "{")
  // A write to a directory that cannot be created fails with code 2, and the core sets no message for it.
  do throws(FFIError) {
    try RunningServer.writePact(port: server.port, to: "/dev/null/pacts")
    Issue.record("the write should fail")
  } catch {
    guard case .pactFileWriteFailed(let code, _, let message) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(code == 2)
    #expect(message == "the Pact core reported an I/O error", "\(message)")
  }
  await server.shutdown()
}
