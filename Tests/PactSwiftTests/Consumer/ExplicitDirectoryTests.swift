import Foundation
import PactSwift
import Testing

@Suite("MockServiceWithDirectoryPath", .timeLimit(.minutes(2))) struct ExplicitDirectoryTests {
  @Test("testRunAPactTest") func writesToTheGivenDirectory() async throws {
    let consumer = "custom-dir-consumer"
    let provider = "provider"
    try await withTemporaryDirectory { base in
      let directory = base.appending(path: "custom/path", directoryHint: .isDirectory)
      #expect(!FileManager.default.fileExists(atPath: directory.path))

      let interaction = Interaction("a request for animals with children")
        .given("animals have children")
        .withRequest(method: .get, path: "/animals")
        .willRespondWith(
          status: 200,
          body: ["animals": .eachLike(["children": .eachLike(.like("Mary"), min: 0)])]
        )
      let reply = try await makePact(directory, consumer: consumer, provider: provider, mode: .merge)
        .run(interaction) { server in
          try await call(server, "/animals")
        }
      #expect(reply.status == 200)

      #expect(pactFileExists(in: directory, consumer: consumer, provider: provider))
      let file = try readPact(in: directory, consumer: consumer, provider: provider)
      #expect(file.interactionDescriptions == ["a request for animals with children"])
    }
  }
}
