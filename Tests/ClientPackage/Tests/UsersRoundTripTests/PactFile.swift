import Foundation

/// The parts of a pact file the tests look at, decoded from the file the consumer wrote.
struct PactFile: Decodable {
  struct Party: Decodable {
    let name: String
  }

  struct ProviderState: Decodable {
    let name: String
    /// States without parameters have no `params` key.
    let params: [String: String]?
  }

  struct Matcher: Decodable {
    let match: String
    let min: Int?
    let regex: String?
  }

  /// A matching rule, in the `{"combine": ..., "matchers": [...]}` form or as one matcher.
  struct Rule: Decodable {
    let matchers: [Matcher]

    private enum Keys: String, CodingKey { case matchers }

    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: Keys.self)
      if container.contains(.matchers) {
        matchers = try container.decode([Matcher].self, forKey: .matchers)
      } else {
        matchers = [try Matcher(from: decoder)]
      }
    }
  }

  struct MatchingRules: Decodable {
    let body: [String: Rule]?
    let header: [String: Rule]?
  }

  struct Generator: Decodable {
    let type: String
    let expression: String?
  }

  struct Generators: Decodable {
    let path: Generator?
  }

  struct Request: Decodable {
    let method: String
    let path: String
    let generators: Generators?
  }

  struct Response: Decodable {
    let status: Int
    let matchingRules: MatchingRules?
  }

  struct Interaction: Decodable {
    let description: String
    let providerStates: [ProviderState]?
    let request: Request
    let response: Response
  }

  struct Metadata: Decodable {
    struct Specification: Decodable {
      let version: String
    }

    let pactSpecification: Specification
  }

  let consumer: Party
  let provider: Party
  let interactions: [Interaction]
  let metadata: Metadata

  init(contentsOf file: URL) throws {
    self = try JSONDecoder().decode(PactFile.self, from: Data(contentsOf: file))
  }

  func interaction(_ description: String) -> Interaction? {
    interactions.first { $0.description == description }
  }
}
