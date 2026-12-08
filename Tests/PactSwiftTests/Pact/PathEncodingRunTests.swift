import Foundation
import PactSwift
import Testing

@Test(.timeLimit(.minutes(2))) func percentEncodedPathMatchesTheClientsRequest() async throws {
  let interaction = Interaction("get a file with a space")
    .withRequest(method: .get, path: "/a%20b")
    .willRespondWith(status: 200)
  try await withTemporaryDirectory { directory in
    let reply = try await makePact(directory).run(interaction) { server in
      try await send(URLRequest(url: server.baseURL.appending(path: "a b")), trusting: server)
    }
    #expect(reply.status == 200)
  }
}
