import Foundation
import Testing

/// Where the broker is and how to sign in, from the variables Scripts/broker-check sets.
struct BrokerConfig: Sendable {
  let baseURL: URL
  let username: String
  let password: String

  static func fromEnvironment() throws -> BrokerConfig {
    let base = try variable("PACT_BROKER_BASE_URL")
    return BrokerConfig(
      baseURL: try #require(URL(string: base), "PACT_BROKER_BASE_URL is not a URL: \(base)"),
      username: try variable("PACT_BROKER_USERNAME"),
      password: try variable("PACT_BROKER_PASSWORD"))
  }

  private static func variable(_ name: String) throws -> String {
    try #require(
      ProcessInfo.processInfo.environment[name],
      "\(name) is not set. Run Scripts/broker-check: it starts the broker and sets the PACT_BROKER_* variables.")
  }
}

/// One row of the broker's matrix, with the keys the check reads.
struct MatrixRow: Decodable, Sendable {
  struct Party: Decodable, Sendable {
    let name: String
  }

  struct VerificationResult: Decodable, Sendable {
    let success: Bool
  }

  let consumer: Party
  let provider: Party
  let verificationResult: VerificationResult?
}

private struct Matrix: Decodable {
  let matrix: [MatrixRow]
}

/// A broker answered with a status the check did not expect.
struct BrokerAPIError: Error, CustomStringConvertible {
  let method: String
  let path: String
  let status: Int
  let body: String

  var description: String { "\(method) \(path) answered \(status): \(body)" }
}

/// The few calls of the broker's HTTP API that the check makes itself, with basic authentication.
struct BrokerAPI: Sendable {
  let config: BrokerConfig

  /// Publishes a pact file as the pact of `consumer` at `version` with `provider`.
  func publishPact(file: URL, consumer: String, provider: String, version: String) async throws {
    _ = try await send(
      "PUT", "pacts/provider/\(provider)/consumer/\(consumer)/version/\(version)", body: Data(contentsOf: file))
  }

  /// Gives a consumer version a tag.
  func tag(consumer: String, version: String, tag: String) async throws {
    _ = try await send("PUT", "pacticipants/\(consumer)/versions/\(version)/tags/\(tag)", body: Data("{}".utf8))
  }

  /// The matrix rows of one consumer version against one provider version.
  func matrix(consumer: String, version: String, provider: String, providerVersion: String) async throws
    -> [MatrixRow]
  {
    let query = [
      URLQueryItem(name: "q[][pacticipant]", value: consumer),
      URLQueryItem(name: "q[][version]", value: version),
      URLQueryItem(name: "q[][pacticipant]", value: provider),
      URLQueryItem(name: "q[][version]", value: providerVersion),
    ]
    let data = try await send("GET", "matrix", query: query)
    return try JSONDecoder().decode(Matrix.self, from: data).matrix
  }

  private func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws
    -> Data
  {
    let url = config.baseURL.appending(path: path)
    var components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    if !query.isEmpty { components.queryItems = query }
    var request = URLRequest(url: try #require(components.url))
    request.httpMethod = method
    request.timeoutInterval = 30
    // The tag and matrix resources only provide application/hal+json (the matrix also text/plain), and the broker
    // answers 406 to an Accept header that names neither. The pact resource provides application/json as well.
    request.setValue("application/hal+json, application/json", forHTTPHeaderField: "Accept")
    let credentials = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
    request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard (200..<300).contains(http.statusCode) else {
      throw BrokerAPIError(
        method: method, path: path, status: http.statusCode, body: String(decoding: data, as: UTF8.self))
    }
    return data
  }
}
