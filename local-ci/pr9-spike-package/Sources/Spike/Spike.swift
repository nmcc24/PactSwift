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
  /// Extra spike S9-E2 (not in the brief): nil leaves the core default.
  public var noPactsIsError: Bool? = nil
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
    if let e = c.noPactsIsError {
      print("SPIKE set_no_pacts_is_error(\(e)) returned \(pactffi_verifier_set_no_pacts_is_error(h, e ? 1 : 0))")
    }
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
