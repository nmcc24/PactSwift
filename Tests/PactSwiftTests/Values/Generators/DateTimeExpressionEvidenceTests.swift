import Foundation
import PactSwift
import Testing

/// What the Pact core does with a date-time expression at run time, which `dateTimeExpression(_:format:)` documents:
/// PactSwift cannot check an expression before the run, and the core keeps the example when it cannot evaluate one.
@Suite("Date-time expression evidence", .timeLimit(.minutes(2)))
struct DateTimeExpressionEvidenceTests {
  /// The example that `dateTimeExpression` writes for the format `yyyy-MM-dd`, formatted in UTC.
  private static let example = "2000-02-03"

  /// The `due` value that the client receives from a mock server that answers with `expression`.
  private func receivedDue(_ expression: String) async throws -> String {
    let interaction = Interaction("a due date")
      .withRequest(method: .get, path: "/x")
      .willRespondWith(status: 200, body: ["due": .dateTimeExpression(expression, format: "yyyy-MM-dd")])
    return try await withTemporaryDirectory { directory in
      let text = try await makePact(directory).run(interaction) { server in
        let reply = try await call(server, "/x")
        #expect(reply.status == 200)
        return reply.text
      }
      return try #require(try TestJSON.parse(text)["due"]?.string, "no due in \(text)")
    }
  }

  @Test func aMistypedExpressionKeepsTheExample() async throws {
    let due = try await receivedDue("tomorow")
    #expect(due == Self.example)
  }

  @Test func aValidExpressionReplacesTheExample() async throws {
    let due = try await receivedDue("today + 1 day")
    #expect(due != Self.example)
    let formatter = exampleFormatter("yyyy-MM-dd", timeZone: .current)
    #expect(formatter.date(from: due) != nil, "\(due) does not parse with the format")
  }
}
