import Foundation
import PactSwiftVerifier
import Testing
import UsersProvider

/// A pact that `UsersAPI` wrote through PactSwift, verified against the users service the way a provider's own test
/// would. Every test makes its own directory, store and server, so they run in parallel.
@Suite(.timeLimit(.minutes(2))) struct RoundTripTests {
  private static let descriptions: Set = [
    "a request for a missing user",
    "a request for a user",
    "a request for all users",
    "a request to create a user",
  ]

  @Test func consumerPactVerifiesAgainstTheService() async throws {
    try await withTemporaryDirectory { directory in
      _ = try await UsersContract.writePact(into: directory)
      try await withProvider(release: .v1) { server, log in
        let report = try await ProviderVerifier().verify(options: options(for: server, directory: directory))
        #expect(report.passed)
        #expect(report.interactions.count == 4)
        #expect(report.interactions.allSatisfy { $0.passed })
        #expect(report.interactions.allSatisfy { $0.consumer == "user-client" })
        #expect(Set(report.interactions.map(\.description)) == Self.descriptions)
        let user = report.interactions.first { $0.description == "a request for a user" }
        #expect(user?.providerStates == ["a user exists"])

        // The id of the state change reply reached the request path, and the parameter reached the handler.
        #expect(await log.stateChangeCount() == 4)
        #expect(await log.apiRequests() == expectedAPIRequests)
        #expect(
          await log.stateChanges.contains(
            StateChange(action: "setup", params: ["name": "Mary"], state: "a user exists")))
        #expect(await log.seeded.contains { $0.id == 42 && $0.name == "Mary" })
      }
    }
  }

  @Test func pactFileComesFromTheConsumer() async throws {
    try await withTemporaryDirectory { directory in
      let file = try PactFile(contentsOf: try await UsersContract.writePact(into: directory))
      #expect(file.consumer.name == "user-client")
      #expect(file.provider.name == "users")
      #expect(file.interactions.count == 4)
      #expect(file.metadata.pactSpecification.version == "3.0.0")

      let user = try #require(file.interaction("a request for a user"))
      #expect(user.providerStates?.map(\.name) == ["a user exists"])
      #expect(user.providerStates?.first?.params == ["name": "Mary"])
      #expect(user.request.generators?.path?.type == "ProviderState")
      #expect(user.request.generators?.path?.expression == "/users/${id}")
      #expect(user.response.matchingRules?.body?["$.id"]?.matchers.map(\.match) == ["integer"])
      #expect(user.response.matchingRules?.body?["$.name"]?.matchers.map(\.match) == ["type"])

      let everyone = try #require(file.interaction("a request for all users"))
      let list = try #require(everyone.response.matchingRules?.body?["$"]?.matchers.first)
      #expect(list.match == "type")
      #expect(list.min == 1)
      #expect(everyone.response.matchingRules?.body?["$[*].id"]?.matchers.map(\.match) == ["integer"])

      let create = try #require(file.interaction("a request to create a user"))
      let location = try #require(create.response.matchingRules?.header?["Location"]?.matchers.first)
      #expect(location.match == "regex")
      #expect(location.regex == "^/users/[0-9]+$")
    }
  }

  @Test func verifyingBeforeTheConsumerWroteFails() async throws {
    try await withTemporaryDirectory { directory in
      try await withProvider(release: .v1) { server, log in
        let error = await failure(of: options(for: server, directory: directory))
        guard let error else {
          Issue.record("verifying an empty directory should have thrown")
          return
        }
        guard case .verificationFailed = error else {
          Issue.record("expected verificationFailed, got \(error)")
          return
        }
        let firstLine = error.description.split(separator: "\n", omittingEmptySubsequences: false).first
        #expect(firstLine == "provider verification failed: the Pact core verified no interaction")
        #expect(await log.requests.isEmpty)
      }
    }
  }
}
