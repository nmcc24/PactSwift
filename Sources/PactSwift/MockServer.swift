public import Foundation

/// How the mock server speaks.
public enum Transport: Sendable, Hashable {
  case http
  /// The Pact core's self-signed certificate. The client under test has to trust it.
  case https
}

/// The mock server of one `Pact.run`.
///
/// Before `run` returns or throws, the mock server is stopped and removed from the Pact core; the core closes its port
/// asynchronously, so a request sent right afterwards can still connect briefly.
public struct MockServer: Sendable, Hashable {
  /// `http(s)://127.0.0.1:<port>`.
  public let baseURL: URL
  public let port: UInt16
  public let transport: Transport

  package init(baseURL: URL, port: UInt16, transport: Transport) {
    self.baseURL = baseURL
    self.port = port
    self.transport = transport
  }
}
