import Foundation
import PactSwift
import Testing

@Suite(.serialized) struct S4RegexRequest {
  @Test(arguments: ["/users/42", "/api/users/42/extra", "/users/42abc"])
  func pathRegex(_ actual: String) async throws {
    try await withTemporaryDirectory { dir in
      let i = Interaction("s4 user").withRequest(method: .get, path: .regex(#"/users/\d+"#, example: "/users/1"))
        .willRespondWith(status: 200)
      do {
        try await Pact(consumer: "s4", provider: "s4p", writer: PactFileWriter(mode: .merge), directory: dir).run(i) { server in
          let reply = try await call(server, actual)
          print("S4 request \(actual): mock server status \(reply.status)")
        }
        print("S4 request \(actual): run passed (verified)")
      } catch {
        print("S4 request \(actual): run threw \(error)")
      }
    }
  }
  @Test(arguments: ["abc", "xxabcxx"])
  func headerRegex(_ actual: String) async throws {
    try await withTemporaryDirectory { dir in
      let i = Interaction("s4 header").withRequest(method: .get, path: "/h", headers: ["X-Thing": .regex("abc", example: "abc")])
        .willRespondWith(status: 200)
      do {
        try await Pact(consumer: "s4", provider: "s4p", writer: PactFileWriter(mode: .merge), directory: dir).run(i) { server in
          let reply = try await call(server, "/h", headers: ["X-Thing": actual])
          print("S4 header \(actual): mock server status \(reply.status)")
        }
        print("S4 header \(actual): run passed (verified)")
      } catch {
        print("S4 header \(actual): run threw \(error)")
      }
    }
  }
}
