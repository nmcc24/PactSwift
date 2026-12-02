import Foundation
import PactFFI
import PactSwift
import Security
import Testing

// SPIKE S1: which client set-ups can reach the core's https mock server.

private let ping = Interaction("s1 ping").withRequest(method: .get, path: "/ping").willRespondWith(status: 200)

private func log(_ s: String) { print("S1 \(s)") }

/// What PactSwift could expose: accept the server trust only for 127.0.0.1 and the server's port.
func acceptsMockServerTrust(_ challenge: URLAuthenticationChallenge, port: UInt16) -> URLCredential? {
  let space = challenge.protectionSpace
  guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
        space.host == "127.0.0.1", space.port == Int(port), let trust = space.serverTrust else { return nil }
  return URLCredential(trust: trust)
}

final class ForwardingDelegate: NSObject, URLSessionTaskDelegate, Sendable {
  let port: UInt16
  init(port: UInt16) { self.port = port }
  func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
    async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    log("(a) challenge host=\(challenge.protectionSpace.host) port=\(challenge.protectionSpace.port) method=\(challenge.protectionSpace.authenticationMethod)")
    if let c = acceptsMockServerTrust(challenge, port: port) { return (.useCredential, c) }
    return (.performDefaultHandling, nil)
  }
}

/// (b): evaluate the trust with an anchor (the leaf itself, or the core's CA) and an SSL policy for `host`.
final class AnchorDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  enum Anchor { case leaf, coreCA }
  let anchor: Anchor
  var results: [String] = []
  let lock = NSLock()
  init(anchor: Anchor) { self.anchor = anchor }
  func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
    async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    let space = challenge.protectionSpace
    guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust else {
      return (.performDefaultHandling, nil)
    }
    let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
    var line = "(b) host=\(space.host) chain=\(chain.count) subjects=\(chain.map { SecCertificateCopySubjectSummary($0) as String? ?? "?" }) leafTail=\(chain.first.map { (SecCertificateCopyData($0) as Data).suffix(12).base64EncodedString() } ?? "-")"
    let anchors: [SecCertificate]
    switch anchor {
    case .leaf:
      anchors = chain.first.map { [$0] } ?? []
      if let leaf = chain.first {
        let out = FileManager.default.temporaryDirectory.appending(path: "s1-leaf.der")
        try? (SecCertificateCopyData(leaf) as Data).write(to: out)
        let pem = try? RunningServer.tlsCACertificate()
        try? pem?.write(to: FileManager.default.temporaryDirectory.appending(path: "s1-core-ca.pem"), atomically: true, encoding: .utf8)
        log("(b) leaf written to \(out.path)")
      }
    case .coreCA:
      let pem = try! RunningServer.tlsCACertificate()
      let b64 = pem.split(separator: "\n").filter { !$0.hasPrefix("-----") }.joined()
      anchors = [SecCertificateCreateWithData(nil, Data(base64Encoded: b64)! as CFData)!]
      line += " coreCA=\(SecCertificateCopySubjectSummary(anchors[0]) as String? ?? "?") same-as-leaf=\(anchors[0] == chain.first)"
    }
    SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, space.host as CFString))
    SecTrustSetAnchorCertificates(trust, anchors as CFArray)
    SecTrustSetAnchorCertificatesOnly(trust, true)
    var error: CFError?
    let ok = unsafe SecTrustEvaluateWithError(trust, &error)
    line += " evaluate=\(ok) error=\(error.map { "\($0)" } ?? "nil")"
    lock.withLock { results.append(line) }
    log(line)
    return ok ? (.useCredential, URLCredential(trust: trust)) : (.cancelAuthenticationChallenge, nil)
  }
}

private func get(_ url: URL, delegate: (any URLSessionDelegate)?) async -> String {
  let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  let start = ContinuousClock.now
  do {
    let (_, response) = try await session.data(from: url)
    return "status \((response as! HTTPURLResponse).statusCode) in \(ContinuousClock.now - start)"
  } catch {
    let ns = error as NSError
    return "error \(ns.domain) \(ns.code) \(ns.localizedDescription) in \(ContinuousClock.now - start)"
  }
}

@Suite(.serialized) struct S1Trust {
  let dir = FileManager.default.temporaryDirectory.appending(path: "s1-pacts")
  func pact() -> Pact { Pact(consumer: "s1", provider: "s1-p", writer: PactFileWriter(mode: .merge), directory: dir, transport: .https) }

  @Test func a_forwardingDelegate() async throws {
    try await pact().run(ping) { server in
      let r = await get(server.baseURL.appending(path: "ping"), delegate: ForwardingDelegate(port: server.port))
      log("(a) 127.0.0.1 + forwarding delegate: \(r)")
      #expect(r.hasPrefix("status 200"))
      let noDelegate = await get(server.baseURL.appending(path: "ping"), delegate: nil)
      log("(a) no delegate: \(noDelegate)")
      let wrongPort = await get(server.baseURL.appending(path: "ping"), delegate: ForwardingDelegate(port: server.port &+ 1))
      log("(a) delegate for another port: \(wrongPort)")
      _ = await get(server.baseURL.appending(path: "ping"), delegate: ForwardingDelegate(port: server.port))
    }
  }

  @Test(arguments: ["leaf", "coreCA"]) func b_anchor(_ which: String) async throws {
    try await pact().run(ping) { server in
      for host in ["localhost", "127.0.0.1"] {
        var c = URLComponents(url: server.baseURL, resolvingAgainstBaseURL: false)!
        c.host = host
        let d = AnchorDelegate(anchor: which == "leaf" ? .leaf : .coreCA)
        let r = await get(c.url!.appending(path: "ping"), delegate: d)
        log("(b) anchor=\(which) host=\(host): \(r)")
      }
      // keep verification happy
      _ = await get(server.baseURL.appending(path: "ping"), delegate: ForwardingDelegate(port: server.port))
    }
  }

  @Test func c_localhostResolution() async throws {
    var hints = unsafe addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM, ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
    var res: UnsafeMutablePointer<addrinfo>?
    let rc = unsafe getaddrinfo("localhost", "80", &hints, &res)
    var order: [String] = []
    var p = unsafe res
    while let ai = unsafe p {
      order.append(unsafe ai.pointee.ai_family == AF_INET6 ? "::1(v6)" : ai.pointee.ai_family == AF_INET ? "127.0.0.1(v4)" : "other")
      unsafe p = ai.pointee.ai_next
    }
    unsafe freeaddrinfo(res)
    log("(c) getaddrinfo(localhost) rc=\(rc) order=\(order)")
    let http = Pact(consumer: "s1", provider: "s1-p-http", writer: PactFileWriter(mode: .merge), directory: dir)
    try await http.run(ping) { server in
      let r = await get(URL(string: "http://localhost:\(server.port)/ping")!, delegate: nil)
      log("(c) http://localhost:<port> (server listens on 127.0.0.1 only): \(r)")
    }
  }
}
