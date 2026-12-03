import Foundation
import Network

/// One HTTP request the server received. Header names are lower case.
public struct HTTPRequest: Sendable, Equatable {
  public let method: String
  /// The request target up to the first `?`.
  public let path: String
  public let headers: [String: String]
  public let body: Data

  public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
    self.method = method
    self.path = path
    self.headers = headers
    self.body = body
  }
}

/// What the server answers.
public struct HTTPResponse: Sendable, Equatable {
  public var status: Int
  public var headers: [String: String]
  public var body: Data

  public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
    self.status = status
    self.headers = headers
    self.body = body
  }

  /// A response with a JSON body. When `value` cannot be encoded the response is a `500` with an empty body.
  public static func json(
    _ status: Int, _ value: some Encodable, headers: [String: String] = [:]
  ) -> HTTPResponse {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let body = try? encoder.encode(value) else { return HTTPResponse(status: 500) }
    var all = ["Content-Type": "application/json"]
    all.merge(headers) { _, new in new }
    return HTTPResponse(status: status, headers: all, body: body)
  }

  func serialized() -> Data {
    var head = "HTTP/1.1 \(status) \(Self.reason(for: status))\r\n"
    for (name, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
    head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    return Data(head.utf8) + body
  }

  private static func reason(for status: Int) -> String {
    switch status {
    case 200: "OK"
    case 201: "Created"
    case 400: "Bad Request"
    case 404: "Not Found"
    case 413: "Content Too Large"
    case 500: "Internal Server Error"
    default: "Status"
    }
  }
}

public enum HTTPServerError: Error, Sendable, Equatable {
  /// The listener became ready without a port.
  case noPort
  /// The listener was cancelled before it became ready.
  case stopped
}

/// A small HTTP/1.1 server on `127.0.0.1` at a port the system picks. Each connection serves one request and
/// closes. It reads a body only when the request has a `Content-Length`, and it answers a request over 1 MiB with
/// `413` and a malformed one with `400`.
public final class HTTPServer: Sendable {
  /// The most a request, head and body together, may hold.
  public static let maximumRequestSize = 1_048_576

  public let port: UInt16
  private let listener: NWListener

  private init(port: UInt16, listener: NWListener) {
    self.port = port
    self.listener = listener
  }

  public var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

  /// Starts listening and returns when the listener is ready. `handler` is called once for each request.
  public static func start(_ handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse) async throws -> HTTPServer {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: parameters)
    let queue = DispatchQueue(label: "users-provider.http-server")
    let (states, stateUpdates) = AsyncStream.makeStream(of: NWListener.State.self)
    listener.stateUpdateHandler = { stateUpdates.yield($0) }
    listener.newConnectionHandler = { connection in
      connection.start(queue: queue)
      receive(on: connection, buffer: Data(), handler: handler)
    }
    listener.start(queue: queue)
    for await state in states {
      switch state {
      case .ready:
        stateUpdates.finish()
        guard let port = listener.port?.rawValue else {
          listener.cancel()
          throw HTTPServerError.noPort
        }
        return HTTPServer(port: port, listener: listener)
      case .failed(let error):
        listener.cancel()
        throw error
      case .cancelled:
        throw HTTPServerError.stopped
      default:
        continue
      }
    }
    throw HTTPServerError.stopped
  }

  /// Stops listening. A request in flight is still answered.
  public func stop() {
    listener.cancel()
  }
}

/// What the bytes read so far make.
private enum Parsed {
  case incomplete
  case request(HTTPRequest)
  case malformed
  /// Over the limit; `unreadBody` is how many declared body bytes have not arrived yet.
  case tooLarge(unreadBody: Int)
}

private func parse(_ buffer: Data) -> Parsed {
  guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
    // The head alone is over the limit and its length is unknown, so read until the client finishes sending.
    return buffer.count > HTTPServer.maximumRequestSize ? .tooLarge(unreadBody: .max) : .incomplete
  }
  let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
  var lines = head.components(separatedBy: "\r\n")
  let requestLine = lines.removeFirst().split(separator: " ")
  guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/") else { return .malformed }
  var headers: [String: String] = [:]
  for line in lines {
    guard let colon = line.firstIndex(of: ":") else { continue }
    headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
  }
  guard let length = Int(headers["content-length"] ?? "0"), length >= 0 else { return .malformed }
  let body = buffer[end.upperBound...]
  if length > HTTPServer.maximumRequestSize || head.utf8.count + length > HTTPServer.maximumRequestSize {
    return .tooLarge(unreadBody: max(0, length - body.count))
  }
  guard body.count >= length else { return .incomplete }
  let target = String(requestLine[1])
  let path = target.firstIndex(of: "?").map { String(target[..<$0]) } ?? target
  return .request(
    HTTPRequest(method: String(requestLine[0]), path: path, headers: headers, body: Data(body.prefix(length))))
}

private func receive(
  on connection: NWConnection, buffer: Data, handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse
) {
  connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
    var buffer = buffer
    if let data { buffer.append(data) }
    switch parse(buffer) {
    case .request(let request):
      Task {
        let response = await handler(request)
        send(response, on: connection, thenDrain: 0)
      }
    case .malformed:
      send(HTTPResponse(status: 400), on: connection, thenDrain: 0)
    case .tooLarge(let unreadBody):
      send(HTTPResponse(status: 413), on: connection, thenDrain: unreadBody)
    case .incomplete:
      if isComplete || error != nil {
        connection.cancel()
      } else {
        receive(on: connection, buffer: buffer, handler: handler)
      }
    }
  }
}

/// Sends the response, then reads and drops the body bytes still on their way, so the client sees the answer and
/// not a reset connection, and closes.
private func send(_ response: HTTPResponse, on connection: NWConnection, thenDrain remaining: Int) {
  connection.send(
    content: response.serialized(),
    completion: .contentProcessed { _ in
      if remaining > 0 {
        drain(connection, remaining: remaining)
      } else {
        connection.cancel()
      }
    })
}

private func drain(_ connection: NWConnection, remaining: Int) {
  connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
    let left = remaining - (data?.count ?? 0)
    if left <= 0 || isComplete || error != nil {
      connection.cancel()
    } else {
      drain(connection, remaining: left)
    }
  }
}
