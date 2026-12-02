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
