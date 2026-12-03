import Foundation
import Network

// Spike S2: a scratch provider on Network.framework that logs every request. Shaped like the main package's
// StubServer; scratch code only.

struct SpikeRequest: Sendable {
  let method: String
  let target: String
  let headers: [String: String]
  let body: Data

  var path: String { String(target.split(separator: "?", maxSplits: 1).first ?? "") }
  var text: String { String(decoding: body, as: UTF8.self) }

  static func parse(_ buffer: Data) -> SpikeRequest? {
    guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
    let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
    var lines = head.split(separator: "\r\n", omittingEmptySubsequences: false).map(String.init)
    let requestLine = lines.removeFirst().split(separator: " ")
    guard requestLine.count >= 2 else { return nil }
    var headers: [String: String] = [:]
    for line in lines {
      guard let colon = line.firstIndex(of: ":") else { continue }
      headers[line[..<colon].lowercased()] = String(line[line.index(after: colon)...]).trimmingPrefix(" ").description
    }
    let length = Int(headers["content-length"] ?? "0") ?? 0
    let body = buffer[end.upperBound...]
    guard body.count >= length else { return nil }
    return SpikeRequest(
      method: String(requestLine[0]), target: String(requestLine[1]), headers: headers, body: Data(body.prefix(length)))
  }
}

struct SpikeResponse: Sendable {
  var status: Int
  var headers: [String: String] = [:]
  var body = Data()

  static func json(_ status: Int, _ value: some Encodable, headers: [String: String] = [:]) -> SpikeResponse {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = (try? encoder.encode(value)) ?? Data()
    return SpikeResponse(status: status, headers: headers.merging(["Content-Type": "application/json"]) { a, _ in a }, body: data)
  }

  func serialized() -> Data {
    var head = "HTTP/1.1 \(status) Spike\r\n"
    for (name, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
    head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
    return Data(head.utf8) + body
  }
}

enum SpikeServerError: Error { case noPort, stopped }

final class SpikeServer: Sendable {
  let port: UInt16
  private let listener: NWListener

  private init(port: UInt16, listener: NWListener) {
    self.port = port
    self.listener = listener
  }

  var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

  static func start(_ handler: @escaping @Sendable (SpikeRequest) async -> SpikeResponse) async throws -> SpikeServer {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: parameters)
    let queue = DispatchQueue(label: "spike.provider")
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
        guard let port = listener.port?.rawValue else { throw SpikeServerError.noPort }
        return SpikeServer(port: port, listener: listener)
      case .failed(let error):
        listener.cancel()
        throw error
      case .cancelled:
        throw SpikeServerError.stopped
      default:
        continue
      }
    }
    throw SpikeServerError.stopped
  }

  func stop() { listener.cancel() }
}

private func receive(
  on connection: NWConnection, buffer: Data, handler: @escaping @Sendable (SpikeRequest) async -> SpikeResponse
) {
  connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
    var buffer = buffer
    if let data { buffer.append(data) }
    if let request = SpikeRequest.parse(buffer) {
      Task {
        let response = await handler(request)
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in connection.cancel() })
      }
    } else if isComplete || error != nil {
      connection.cancel()
    } else {
      receive(on: connection, buffer: buffer, handler: handler)
    }
  }
}
