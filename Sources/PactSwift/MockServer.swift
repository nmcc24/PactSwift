public import Foundation

/// How the mock server speaks.
///
/// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`.
@nonexhaustive
public enum Transport: Sendable, Hashable {
  case http
  /// TLS, with a self-signed certificate that the Pact core makes for each mock server. The certificate names
  /// `localhost` only, and no certificate authority signs it, so no client trusts it by default. Trust it with
  /// ``MockServer/trustCredential(for:)`` in your `URLSessionDelegate`, or with ``MockServerTrustDelegate``.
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

extension MockServer {
  /// The credential that trusts this mock server, for a server-trust challenge in a `URLSessionDelegate`.
  ///
  /// It is non-nil only for a server-trust challenge from host `127.0.0.1` on this server's ``port``, when the
  /// transport is ``Transport/https``. For any other challenge, host or port it is nil, so the delegate goes on with
  /// its own handling, usually `.performDefaultHandling`. Send requests to ``baseURL``: a request to `localhost` is
  /// not trusted.
  ///
  /// The credential accepts the certificate the server presents without checking it: the Pact core makes a new
  /// self-signed certificate for each server, and no certificate authority signs it, so there is nothing to check it
  /// against. So what it trusts is whatever answers TLS on `127.0.0.1` at this port, not this server alone; a proxy
  /// that carries loopback traffic would be trusted too. Use it in tests only, and only inside the body of
  /// ``Pact/run(_:body:)-(Interaction...,_)``: after `run` returns, the port may belong to another process, so do not keep a
  /// session or delegate made with this server.
  ///
  /// The completion-handler `Pact.run` gives its body only a `URL`, so it cannot call this method. With `.https`,
  /// move to ``Pact/run(_:body:)-(Interaction...,_)``, or keep a delegate of your own that trusts `127.0.0.1` on that port.
  ///
  /// A client module whose default isolation is `MainActor` has to declare its own delegate `nonisolated`.
  ///
  /// ```swift
  /// func urlSession(
  ///   _ session: URLSession,
  ///   didReceive challenge: URLAuthenticationChallenge
  /// ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
  ///   if let credential = server.trustCredential(for: challenge) { return (.useCredential, credential) }
  ///   return (.performDefaultHandling, nil)
  /// }
  /// ```
  public func trustCredential(for challenge: URLAuthenticationChallenge) -> URLCredential? {
    let space = challenge.protectionSpace
    // The host must match the one `Pact.mockServer(on:)` puts in `baseURL`: change both together.
    guard transport == .https,
      space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
      space.host == "127.0.0.1",
      space.port == Int(port),
      let trust = space.serverTrust
    else {
      return nil
    }
    return URLCredential(trust: trust)
  }
}

/// A `URLSessionDelegate` that accepts the certificate of whatever answers at `127.0.0.1` on one https mock server's
/// port, without evaluating it, and gives every other challenge the system's default handling. A proxy that carries
/// loopback traffic would be trusted too. Use it only inside the body of ``Pact/run(_:body:)-(Interaction...,_)``: after `run`
/// returns, the port may belong to another process. To combine the check with a delegate of your own, call
/// ``MockServer/trustCredential(for:)`` from it instead.
///
/// It is a session delegate only: it does not conform to `URLSessionTaskDelegate`, so it cannot be passed as the
/// per-task delegate of `URLSession.shared`. Make a session with it, with
/// `URLSession(configuration:delegate:delegateQueue:)`.
public final class MockServerTrustDelegate: NSObject, URLSessionDelegate, Sendable {
  private let server: MockServer

  public init(server: MockServer) {
    self.server = server
  }

  public func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge
  ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    if let credential = server.trustCredential(for: challenge) { return (.useCredential, credential) }
    return (.performDefaultHandling, nil)
  }
}
