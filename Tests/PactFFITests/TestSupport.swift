import Foundation
@testable import PactFFI

let testPactSwiftVersion = "2.0.0-dev"

#if os(macOS)
  /// Whether the Thread Sanitizer runtime is loaded (`swift test --sanitize=thread`). An exit test's child process
  /// aborts at startup under Thread Sanitizer, whatever its body: Swift Testing launches it without the sanitizer
  /// runtime injected, and the runtime's interceptor check calls `Die`. So the exit tests are disabled when it is
  /// loaded; see `Documentation/RELEASING.md`, "Thread Sanitizer".
  let threadSanitizerIsLoaded = unsafe dlsym(UnsafeMutableRawPointer(bitPattern: -2), "__tsan_init") != nil
#endif

/// Any JSON value, to read the pact files the tests write.
indirect enum JSONValue: Hashable, Decodable {
  case string(String)
  case number(Double)
  case bool(Bool)
  case null
  case array([JSONValue])
  case object([String: JSONValue])

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: JSONValue].self))
    }
  }
}

extension JSONValue {
  subscript(_ key: String) -> JSONValue? {
    guard case .object(let members) = self else { return nil }
    return members[key]
  }

  subscript(_ index: Int) -> JSONValue? {
    guard case .array(let elements) = self, elements.indices.contains(index) else { return nil }
    return elements[index]
  }

  var elementCount: Int? {
    guard case .array(let elements) = self else { return nil }
    return elements.count
  }
}

/// A directory that is removed when `body` ends, so every test has its own.
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "pactswift-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  return try await body(directory)
}

func readJSON(at url: URL) throws -> JSONValue {
  try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
}

/// Accepts the mock server's self-signed certificate for 127.0.0.1 and nothing else.
final class LoopbackTrustDelegate: NSObject, URLSessionDelegate, Sendable {
  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge
  ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    let space = challenge.protectionSpace
    guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
      space.host == "127.0.0.1",
      let trust = space.serverTrust
    else {
      return (.performDefaultHandling, nil)
    }
    return (.useCredential, URLCredential(trust: trust))
  }
}

struct HTTPReply: Sendable {
  var status: Int
  var body: Data
}

func send(_ request: URLRequest, trustingLoopback: Bool = false) async throws -> HTTPReply {
  let session =
    trustingLoopback
    ? URLSession(configuration: .ephemeral, delegate: LoopbackTrustDelegate(), delegateQueue: nil)
    : URLSession(configuration: .ephemeral)
  defer { session.finishTasksAndInvalidate() }
  let (body, response) = try await session.data(for: request)
  guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
  return HTTPReply(status: http.statusCode, body: body)
}

func request(
  _ method: String,
  _ url: String,
  headers: [String: String] = [:],
  body: String? = nil
) throws -> URLRequest {
  guard let url = URL(string: url) else { throw URLError(.badURL) }
  var request = URLRequest(url: url)
  request.httpMethod = method
  for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
  request.httpBody = body.map { Data($0.utf8) }
  return request
}

/// A request and response with no matchers, for tests that are about something else.
func simpleInteraction(_ description: String, path: String = "/ping") -> InteractionPayload {
  InteractionPayload(
    description: description,
    request: RequestPayload(method: "GET", path: path),
    response: ResponsePayload(status: 200)
  )
}
