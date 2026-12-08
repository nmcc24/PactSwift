import Foundation
import PactSwift
import Testing

/// A request to send to the mock server. `path` includes the query string.
struct Probe: Sendable {
  var method: String
  var path: String
  var headers: [String: String] = [:]
  var body: String? = nil
}

private func send(_ probe: Probe, to server: MockServer) async throws -> HTTPReply {
  try await call(server, probe.path, method: probe.method, headers: probe.headers, body: probe.body)
}

/// Runs `interaction` twice through `Pact.run`, each in a fresh directory: once sending `matching`, which must
/// pass, and once sending `notMatching`, which must throw `verificationFailed` with a detail of `expectedDetail`.
/// Returns the pact file written by the passing run.
///
/// Covers the run layer for one interaction. The golden regression in `Regression/Golden.swift` drives several
/// interactions with probes read back from the core.
@discardableResult
func roundTrip(
  _ interaction: Interaction,
  matching: Probe,
  notMatching: Probe?,
  expectedDetail: String?,
  sourceLocation: SourceLocation = #_sourceLocation
) async throws -> TestJSON {
  let written = try await withTemporaryDirectory { directory in
    try await makePact(directory).run(interaction) { server in
      _ = try await send(matching, to: server)
    }
    return try readPact(at: directory.appending(path: "web-users.json"))
  }

  if let notMatching {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError(
        {
          try await makePact(directory).run(interaction) { server in
            _ = try await send(notMatching, to: server)
          }
        },
        sourceLocation: sourceLocation
      )
      guard case .verificationFailed(let failure)? = error, failure.bodyError == nil else {
        Issue.record("expected verificationFailed, got \(String(describing: error))", sourceLocation: sourceLocation)
        return
      }
      let mismatches = failure.mismatches
      if let expectedDetail {
        let types = mismatches.flatMap(\.details).map(\.type)
        #expect(
          types.contains(expectedDetail),
          "expected a \(expectedDetail), got \(mismatches)",
          sourceLocation: sourceLocation
        )
      }
      #expect(
        !FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path),
        "a failed run wrote a file",
        sourceLocation: sourceLocation
      )
    }
  }
  return written
}
