import Foundation
import PactSwift
import PactSwiftVerifier
import Testing

// Spike S2/S3: four interactions written by Pact.run, then verified against SpikeProvider. Everything observed goes
// to $SPIKE_OUTPUT/<scenario>.txt (TEST_RUNNER_SPIKE_OUTPUT on the simulator).

struct ClientUser: Decodable, Equatable { let id: Int; let name: String }

enum SpikeClient {
  static func get(_ url: URL) async throws -> (Int, Data, HTTPURLResponse) {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(from: url)
    let http = try #require(response as? HTTPURLResponse)
    return (http.statusCode, data, http)
  }

  static func post(_ url: URL, json: String) async throws -> (Int, Data, HTTPURLResponse) {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(json.utf8)
    let (data, response) = try await session.data(for: request)
    let http = try #require(response as? HTTPURLResponse)
    return (http.statusCode, data, http)
  }
}

enum SpikeContract {
  static let userBody: PactValue = ["id": .integerLike(1), "name": .like("Mary")]

  static let interactions: [Interaction] = [
    Interaction("a request for a user")
      .given("a user exists", ["name": "Mary"])
      .withRequest(method: .get, path: .fromProviderState("/users/${id}", example: "/users/1"))
      .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: userBody),
    Interaction("a request for all users")
      .given("two users exist")
      .withRequest(method: .get, path: "/users")
      .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: .eachLike(userBody, min: 1)),
    Interaction("a request for a missing user")
      .given("no users exist")
      .withRequest(method: .get, path: "/users/99")
      .willRespondWith(status: 404, headers: ["Content-Type": "application/json"], body: ["error": .like("user 99 not found")]),
    Interaction("a request to create a user")
      .given("no users exist")
      .withRequest(method: .post, path: "/users", headers: ["Content-Type": "application/json"], body: ["name": .like("Ann")])
      .willRespondWith(
        status: 201,
        headers: ["Content-Type": "application/json", "Location": .regex("^/users/[0-9]+$", example: "/users/1")],
        body: ["id": .integerLike(1), "name": .like("Ann")]),
  ]

  /// Each interaction in its own run, as consumer tests do; returns the pact file.
  static func writePact(into directory: URL) async throws -> URL {
    let pact = Pact(consumer: "user-client", provider: "users", writer: PactFileWriter(mode: .merge), directory: directory)
    try await pact.run(interactions[0]) { server in
      let (status, data, _) = try await SpikeClient.get(server.baseURL.appending(path: "users/1"))
      #expect(status == 200)
      #expect(try JSONDecoder().decode(ClientUser.self, from: data) == ClientUser(id: 1, name: "Mary"))
    }
    try await pact.run(interactions[1]) { server in
      let (status, data, _) = try await SpikeClient.get(server.baseURL.appending(path: "users"))
      #expect(status == 200)
      #expect(try JSONDecoder().decode([ClientUser].self, from: data) == [ClientUser(id: 1, name: "Mary")])
    }
    try await pact.run(interactions[2]) { server in
      let (status, _, _) = try await SpikeClient.get(server.baseURL.appending(path: "users/99"))
      #expect(status == 404)
    }
    try await pact.run(interactions[3]) { server in
      let (status, data, response) = try await SpikeClient.post(server.baseURL.appending(path: "users"), json: #"{"name":"Ann"}"#)
      #expect(status == 201)
      #expect(response.value(forHTTPHeaderField: "Location") == "/users/1")
      #expect(try JSONDecoder().decode(ClientUser.self, from: data) == ClientUser(id: 1, name: "Ann"))
    }
    return directory.appending(path: "user-client-users.json")
  }
}

struct Scenario: Sendable, CustomTestStringConvertible {
  let name: String
  let release: SpikeRelease
  let stateReply: StateReply
  var testDescription: String { name }
}

@Suite(.timeLimit(.minutes(2))) struct SpikeRoundTripTests {
  static let scenarios = [
    Scenario(name: "s2-v1", release: .v1, stateReply: .id),
    Scenario(name: "s2-v2", release: .v2, stateReply: .id),
    Scenario(name: "s2-status500", release: .status500, stateReply: .id),
    Scenario(name: "s3-v1-empty-state-reply", release: .v1, stateReply: .empty),
  ]

  @Test(arguments: scenarios) func roundTrip(_ scenario: Scenario) async throws {
    let output = ProcessInfo.processInfo.environment["SPIKE_OUTPUT"].map { URL(filePath: $0, directoryHint: .isDirectory) }
      ?? FileManager.default.temporaryDirectory.appending(path: "spike-output", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "spike-s2-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }

    let file = try await SpikeContract.writePact(into: directory)
    var record = "# \(scenario.name)\n\n## pact file\n" + String(decoding: try Data(contentsOf: file), as: UTF8.self) + "\n"

    let provider = SpikeProvider(release: scenario.release, stateReply: scenario.stateReply)
    let server = try await SpikeServer.start { await provider.handle($0) }
    defer { server.stop() }
    let options = ProviderVerifier.Options(
      provider: .init(name: "users", url: server.baseURL, port: Int(server.port)),
      pactsSource: .directories([directory.path]),
      stateChangeURL: server.baseURL.appending(path: "_pact/provider-states"),
      requestTimeout: .seconds(5))

    let report: VerificationReport
    do {
      report = try await ProviderVerifier().verify(options: options)
      record += "\n## result: passed\n"
    } catch {
      record += "\n## result: thrown\n### VerificationError.description\n\(error.description)\n"
      guard case .verificationFailed(let failed) = error else {
        try Data(record.utf8).write(to: output.appending(path: "\(scenario.name).txt"))
        Issue.record("not verificationFailed: \(error)")
        return
      }
      report = failed
    }
    record += "\n## report.passed: \(report.passed)\n## sourceFailures: \(report.sourceFailures)\n## interactions\n"
    for result in report.interactions {
      record += "- consumer=\(result.consumer ?? "nil") description=\(result.description) states=\(result.providerStates) "
        + "passed=\(result.passed) pending=\(result.pending)\n"
      for line in result.mismatches { record += "  mismatch: \(line)\n" }
    }
    record += "\n## provider request log (in order)\n" + (await provider.log.lines).joined(separator: "\n") + "\n"
    record += "\n## state-change request bodies\n" + (await provider.log.stateBodies).joined(separator: "\n") + "\n"
    record += "\n## state-change replies\n" + (await provider.log.stateReplies).joined(separator: "\n") + "\n"
    record += "\n## report.output\n\(report.output)\n"
    try Data(record.utf8).write(to: output.appending(path: "\(scenario.name).txt"))
    if scenario.name == "s2-v1" { #expect(report.passed) } else { #expect(!report.passed) }
  }
}
