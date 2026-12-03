import Foundation
import PactSwift
import PactSwiftVerifier
import Testing
import UserClient
import UsersService

/// Spike S1: both PactSwift products in one test target of a client package.
@Suite(.timeLimit(.minutes(2))) struct LinkTests {
  @Test func bothProductsLinkAndRun() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "spike-s1-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let pact = Pact(consumer: "spike-client", provider: UsersServiceModule.name, writer: PactFileWriter(mode: .merge), directory: directory)
    let interaction = Interaction("get user 1")
      .withRequest(method: .get, path: "/users/1")
      .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: ["id": .integerLike(1), "name": .like("Mary")])
    let user = try await pact.run(interaction) { server in try await UsersAPI(baseURL: server.baseURL).user(id: 1) }
    #expect(user == User(id: 1, name: "Mary"))

    let empty = directory.appending(path: "empty", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    let options = ProviderVerifier.Options(
      provider: .init(name: "nobody", url: URL(string: "http://127.0.0.1:1"), port: 1),
      pactsSource: .directories([empty.path]))
    do {
      _ = try await ProviderVerifier().verify(options: options)
      Issue.record("an empty directory should not verify")
    } catch {
      guard case .verificationFailed(let report) = error else {
        Issue.record("expected verificationFailed, got \(error)")
        return
      }
      #expect(report.interactions.isEmpty)
    }
  }
}
