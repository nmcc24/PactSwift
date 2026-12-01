internal import CPactFFI
internal import Dispatch
internal import Foundation

/// A running mock server. It owns the server and the pact handle it was started from. Its owner ends it with
/// ``shutdown()``, which `Pact.run` awaits on every path; a server dropped without it is still cleaned up, later, on
/// the core's executor. It is not copyable, so there is exactly one owner.
///
/// A noncopyable local may be destroyed after its last use, not at the end of its scope. Keep using the server after
/// the awaits that need it alive (for example `await server.mismatches()`), or end it with `shutdown()`.
package struct RunningServer: ~Copyable, Sendable {
  /// The port the OS picked on 127.0.0.1.
  package let port: UInt16
  package let tls: Bool
  let pact: UInt16

  init(port: UInt16, pact: UInt16, tls: Bool) {
    self.port = port
    self.pact = pact
    self.tls = tls
  }

  /// True when every expected request arrived and matched, and no other request did.
  package var allRequestsMatched: Bool { get async { await Self.allRequestsMatched(port: port) } }

  package func mismatches() async throws(FFIError) -> [MismatchPayload] { try await Self.mismatches(port: port) }

  /// Writes `<consumer>-<provider>.json` into `directory`. With `overwrite: false` the core
  /// merges with a file that is already there, and locks it while it does.
  package func writePact(to directory: String, overwrite: Bool) async throws(FFIError) {
    try await Self.writePact(port: port, to: directory, overwrite: overwrite)
  }

  @PactCoreActor
  package static func allRequestsMatched(port: UInt16) -> Bool {
    pactffi_mock_server_matched(Int32(port))
  }

  @PactCoreActor
  package static func mismatches(port: UInt16) throws(FFIError) -> [MismatchPayload] {
    // The server owns this string and frees it in cleanup, so it is copied and never deleted.
    guard let json = unsafe copyBorrowedCString(pactffi_mock_server_mismatches(Int32(port))) else {
      throw .mockServerNotFound(port: port)
    }
    return try MismatchPayload.decode(json: json)
  }

  /// Writes the pact of the server on `port`. The caller keeps the `RunningServer` alive until this returns.
  ///
  /// `pactffi_write_pact_file` sets the core's last error only when the core panics. A write that
  /// fails normally (code 2) is logged by the core and carries the header text only.
  @PactCoreActor
  package static func writePact(port: UInt16, to directory: String, overwrite: Bool) throws(FFIError) {
    let before = FFIError.coreMessage()
    let code = try unsafe withCString(directory, argument: "directory") { (d) throws(FFIError) -> Int32 in
      unsafe pactffi_write_pact_file(Int32(port), d, overwrite)
    }
    guard code == 0 else {
      throw FFIError.writeFailure(code: code, message: FFIError.newCoreMessage(since: before))
    }
  }

  /// Whether the core still knows a mock server on `port`. `shutdown()` removes it before the port is closed. On a
  /// registered port each call stores one more copy of the mismatches text in the server, freed at cleanup.
  @PactCoreActor
  package static func isRegistered(port: UInt16) -> Bool {
    unsafe pactffi_mock_server_mismatches(Int32(port)) != nil
  }

  /// How many servers on `port` the fallback in `deinit` cleaned up. Only tests read it, to tell an awaited
  /// `shutdown()` from the fallback; `Pact.run` never reaches the fallback, so this stays empty in product use.
  @PactCoreActor
  package static func fallbackCleanupCount(port: UInt16) -> Int { fallbackCleanups[port, default: 0] }

  // Keyed by port, and ephemeral ports are reused: another server on the same port can raise the count.
  @PactCoreActor private static var fallbackCleanups: [UInt16: Int] = [:]

  /// The PEM certificate that signs the https mock servers.
  package static func tlsCACertificate() throws(FFIError) -> String {
    guard let pem = unsafe takeOwnedCString(pactffi_get_tls_ca_certificate()), !pem.isEmpty else {
      throw .tlsCertificateUnavailable
    }
    return pem
  }

  /// Stops the server, removes it from the core and frees its pact handle. Before `run` returns or throws, the mock
  /// server is stopped and removed from the Pact core; the core closes its port asynchronously, so a request sent
  /// right afterwards can still connect briefly.
  package consuming func shutdown() async {
    let port = port
    let pact = pact
    discard self
    await Self.stop(port: port, pact: pact)
  }

  @PactCoreActor
  private static func stop(port: UInt16, pact: UInt16) { cleanUp(port: port, pact: pact) }

  /// Reached only when the owner dropped the server without `shutdown()`. A deinit cannot wait and must not block
  /// its thread on the core, so the cleanup is queued on the core's executor.
  deinit {
    let port = port
    let pact = pact
    Task { @PactCoreActor in
      RunningServer.fallbackCleanups[port, default: 0] += 1
      RunningServer.cleanUp(port: port, pact: pact)
    }
  }

  /// On the core's queue only.
  private static func cleanUp(port: UInt16, pact: UInt16) {
    dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))
    if !pactffi_cleanup_mock_server(Int32(port)) {
      PactLogging.error("pactffi_cleanup_mock_server did not find a mock server on port \(port)")
    }
    PactHandle.release(pact)
  }
}

package struct MismatchPayload: Sendable, Hashable, Decodable {
  package enum Kind: Sendable, Hashable {
    case missingRequest, requestNotFound, requestMismatch
    case unknown(String)

    init(_ text: String) {
      switch text {
      case "missing-request": self = .missingRequest
      case "request-not-found": self = .requestNotFound
      case "request-mismatch": self = .requestMismatch
      default: self = .unknown(text)
      }
    }
  }

  package struct Detail: Sendable, Hashable, Decodable {
    /// BodyMismatch, HeaderMismatch, QueryMismatch, PathMismatch, MethodMismatch, ...
    package let type: String
    package let path: String?
    package let key: String?
    package let parameter: String?
    package let mismatch: String?
    /// The core sends these as text. A `BodyMismatch` carries JSON text, so a string value keeps its
    /// quotes (`"\"Mary\""`). Header, query, method and path values are plain text. A JSON value that
    /// is not a string fails the decode with ``FFIError/malformedMismatches(json:message:)``, which
    /// keeps the raw JSON.
    package let expected: String?
    package let actual: String?
  }

  /// Decodes the JSON array that the core returns. Unknown keys are ignored and unknown kinds
  /// become ``Kind/unknown(_:)``.
  package static func decode(json: String) throws(FFIError) -> [MismatchPayload] {
    do {
      return try JSONDecoder().decode([MismatchPayload].self, from: Data(json.utf8))
    } catch {
      throw .malformedMismatches(json: json, message: String(describing: error))
    }
  }

  package let kind: Kind
  package let method: String?
  package let path: String?
  package let details: [Detail]

  private enum CodingKeys: String, CodingKey {
    case kind = "type"
    case method, path
    case details = "mismatches"
  }

  package init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    kind = Kind(try container.decode(String.self, forKey: .kind))
    method = try container.decodeIfPresent(String.self, forKey: .method)
    path = try container.decodeIfPresent(String.self, forKey: .path)
    details = try container.decodeIfPresent([Detail].self, forKey: .details) ?? []
  }
}
