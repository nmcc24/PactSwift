import Foundation
@testable import PactFFI
import Testing

@PactCoreActor @Test(.timeLimit(.minutes(2))) func rejectsInteriorNUL() async throws {
  do throws(FFIError) {
    _ = try PactHandle(consumer: "con\0sumer", provider: "provider", pactSwiftVersion: testPactSwiftVersion)
    Issue.record("an interior NUL should be rejected")
  } catch {
    #expect(error == .invalidCString(argument: "consumer"))
  }
  do throws(FFIError) {
    _ = try PactHandle(consumer: "consumer", provider: "pro\0vider", pactSwiftVersion: testPactSwiftVersion)
    Issue.record("an interior NUL should be rejected")
  } catch {
    #expect(error == .invalidCString(argument: "provider"))
  }
  do throws(FFIError) {
    let handle = try PactHandle(consumer: "consumer", provider: "provider", pactSwiftVersion: testPactSwiftVersion)
    try handle.add(simpleInteraction("a\0b"))
    Issue.record("an interior NUL should be rejected")
  } catch {
    #expect(error == .invalidCString(argument: "description"))
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func nonASCIINamesRoundTrip() async throws {
  try await withTemporaryDirectory { directory in
    let handle = try PactHandle(consumer: "Café ☕", provider: "Prøvider 日本", pactSwiftVersion: testPactSwiftVersion)
    try handle.add(simpleInteraction("ünïcode ✓"))
    let server = try handle.start(tls: false)
    try await server.writePact(to: directory.path, overwrite: true)

    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    #expect(files.count == 1)
    let written = try readJSON(at: try #require(files.first))
    #expect(written["consumer"]?["name"] == .string("Café ☕"))
    #expect(written["provider"]?["name"] == .string("Prøvider 日本"))
    #expect(written["interactions"]?[0]?["description"] == .string("ünïcode ✓"))
    _ = server.port
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func interiorNULInAResponseHeaderLeavesNoInteraction() async throws {
  try await withTemporaryDirectory { directory in
    let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
    try handle.add(simpleInteraction("a ping"))
    let bad = InteractionPayload(
      description: "bad header",
      request: RequestPayload(method: "GET", path: "/bad"),
      response: ResponsePayload(status: 200, headers: [ParameterPayload(name: "X-Id", values: ["a\0b"])])
    )
    do throws(FFIError) {
      try handle.add(bad)
      Issue.record("an interior NUL should be rejected")
    } catch {
      #expect(error == .invalidCString(argument: "header value"))
    }
    let server = try handle.start(tls: false)
    try await server.writePact(to: directory.path, overwrite: true)
    let written = try readJSON(at: directory.appending(path: "web-users.json"))
    #expect(written["interactions"]?.elementCount == 1)
    #expect(written["interactions"]?[0]?["description"] == .string("a ping"))
    _ = server.port
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func nilHeaderValueIsRejected() throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  let bad = InteractionPayload(
    description: "nil header",
    request: RequestPayload(method: "GET", path: "/", headers: [ParameterPayload(name: "X-Id", values: [nil])]),
    response: ResponsePayload(status: 200)
  )
  do throws(FFIError) {
    try handle.add(bad)
    Issue.record("a nil header value should be rejected")
  } catch {
    guard case .interactionRejected(let function, let interaction, let message) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(function == "pactffi_with_header_v2")
    #expect(interaction == "nil header")
    #expect(message.contains("X-Id"))
  }
}

@PactCoreActor @Test(.timeLimit(.minutes(2))) func unknownPactHandleRejectsTheInteraction() throws {
  let stale = PactHandle(adopting: FFIProbe.freedHandle())
  do throws(FFIError) {
    try stale.add(simpleInteraction("a ping"))
    Issue.record("a handle the core does not know should be rejected")
  } catch {
    guard case .interactionRejected(let function, _, let message) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(function == "pactffi_new_interaction")
    #expect(!message.isEmpty)
  }
  // The core freed this handle already, so the deinit must not free it again.
  stale.abandon()
}
