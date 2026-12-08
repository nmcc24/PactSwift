import Foundation
import PactFFI
import PactSwift
import Testing

/// What can go wrong when a pact file that the core wrote is read back.
enum GoldenError: Error, CustomStringConvertible {
  case json(ExactJSONError)
  case snapshot(String)

  var description: String {
    switch self {
    case .json(let error): return "the pact file is not valid JSON: \(error)"
    case .snapshot(let message): return message
    }
  }
}

/// The 1.x golden interactions, written again with the 2.0 API.
///
/// Each `Case` stands for one golden file. `Golden.run` serves its interactions from the real Pact core and
/// reads the requests that the pact itself holds (the examples of its matchers and generators) back from the
/// core, so a request that must match is built from what the core wrote and not from what the test assumes.
/// Then, for each interaction, it breaks one part of that request and expects the core to refuse it.
enum Golden {
  enum Placement: String, Sendable {
    case body, headers, query, path
  }

  /// One step into a body: `["value", 0, "id"]` is `value[0].id`.
  enum Step: Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral {
    case key(String)
    case index(Int)

    init(stringLiteral value: String) { self = .key(value) }
    init(integerLiteral value: Int) { self = .index(value) }
  }

  /// A change that turns the request an interaction expects into one it must refuse.
  enum Mutation: Sendable {
    /// Replaces the value at the steps (no steps: the whole body) with this JSON text.
    case body(at: [Step], json: String)
    /// Sets a header, or removes it with `nil`.
    case header(String, String?)
    /// Sets the values of a query parameter, or removes the parameter with `nil`.
    case query(String, [String]?)
    case path(String)
  }

  /// How the mock server must refuse the mutated request.
  enum Rejection: Sendable {
    /// A detail of a `request-mismatch`, such as `BodyMismatch`.
    case detail(String)
    /// No interaction has that path: `request-not-found`.
    case notFound

    static let body = Rejection.detail("BodyMismatch")
    static let header = Rejection.detail("HeaderMismatch")
    static let query = Rejection.detail("QueryMismatch")
  }

  struct Exchange: Sendable {
    var interaction: Interaction
    var mutation: Mutation
    var rejection: Rejection
  }

  /// One golden file.
  struct Case: Sendable, CustomTestStringConvertible {
    /// The golden file name, such as `somethingLike-headers.json`.
    var file: String
    var consumer: String
    var provider: String
    var exchanges: [Exchange]

    var testDescription: String { file }
  }

  /// 2020-09-13 12:00 UTC, the date that the 1.x recorder used. The example formatter writes dates in UTC, so
  /// the date is the same in every time zone.
  static let fixedDate = Date(timeIntervalSince1970: 1_599_998_400)

  static let userState = Interaction.ProviderState("a user exists", params: ["userId": "100"])

  /// Exactly 9.95. A `Double` literal would be 9.9499999999999993.
  static let price = Decimal(sign: .plus, exponent: -2, significand: 995)

  static let groups: [(name: String, cases: [Case])] = [
    ("plain", plainCases),
    ("matchers", matcherCases),
    ("generators", generatorCases),
    ("nested", nestedCases),
    ("root", rootCases),
    ("containers", containerCases),
    ("eachKeyLike", eachKeyLikeCases),
    ("nonString", nonStringCases),
    ("scenarios", scenarioCases),
    ("contract", contractCases),
  ]

  static let all: [Case] = groups.flatMap { $0.cases }

  // MARK: - Building cases

  /// The interaction that the 1.x recorder built for one value in one placement.
  ///
  /// - Parameters:
  ///   - value: The value to place. For the path placement it is the whole path.
  ///   - wrapsBody: Whether the body is `{"value": value}`, or the value itself.
  ///   - queryValues: The values of the `value` query parameter, when there are several.
  static func single(
    _ slug: String,
    _ placement: Placement,
    _ value: PactValue,
    state: Interaction.ProviderState? = nil,
    wrapsBody: Bool = true,
    queryValues: [PactValue]? = nil,
    mutation: Mutation,
    rejection: Rejection
  ) -> Case {
    var interaction = Interaction("golden \(slug) in \(placement.rawValue)")
    if let state { interaction = interaction.given(state) }
    let json: [String: PactValue] = ["Content-Type": "application/json"]
    switch placement {
    case .body:
      let content: PactValue = wrapsBody ? .object(["value": value]) : value
      interaction =
        interaction
        .withRequest(method: .post, path: .string("/golden/\(slug)"), headers: json, body: content)
        .willRespondWith(status: 200, headers: json, body: content)
    case .headers:
      let header: [String: PactValue] = ["X-Golden": value]
      interaction =
        interaction
        .withRequest(method: .get, path: .string("/golden/\(slug)"), headers: header)
        .willRespondWith(status: 200, headers: header)
    case .query:
      interaction =
        interaction
        .withRequest(method: .get, path: .string("/golden/\(slug)"), query: ["value": queryValues ?? [value]])
        .willRespondWith(status: 200)
    case .path:
      interaction =
        interaction
        .withRequest(method: .get, path: value)
        .willRespondWith(status: 200)
    }
    return Case(
      file: "\(slug)-\(placement.rawValue).json",
      consumer: slug,
      provider: placement.rawValue,
      exchanges: [Exchange(interaction: interaction, mutation: mutation, rejection: rejection)]
    )
  }

  /// A body placement. `bad` is the JSON text that replaces the value at `at`.
  static func bodyCase(
    _ slug: String,
    _ value: PactValue,
    bad: String,
    at: [Step]? = nil,
    wraps: Bool = true,
    state: Interaction.ProviderState? = nil
  ) -> Case {
    let steps: [Step] = at ?? (wraps ? [.key("value")] : [])
    return single(
      slug, .body, value, state: state, wrapsBody: wraps,
      mutation: .body(at: steps, json: bad), rejection: .body)
  }

  /// A header placement. `bad` is the header text that must be refused, or `nil` to remove the header.
  static func headerCase(
    _ slug: String,
    _ value: PactValue,
    bad: String?,
    state: Interaction.ProviderState? = nil
  ) -> Case {
    single(
      slug, .headers, value, state: state,
      mutation: .header("X-Golden", bad), rejection: .header)
  }

  /// A query placement. `bad` are the values that must be refused, or `nil` to remove the parameter.
  static func queryCase(
    _ slug: String,
    _ value: PactValue,
    bad: [String]?,
    values: [PactValue]? = nil,
    state: Interaction.ProviderState? = nil
  ) -> Case {
    single(
      slug, .query, value, state: state, queryValues: values,
      mutation: .query("value", bad), rejection: .query)
  }

  /// A path placement. `bad` is a path that the pact must not serve.
  static func pathCase(
    _ slug: String,
    _ path: PactValue,
    bad: String,
    state: Interaction.ProviderState? = nil
  ) -> Case {
    single(slug, .path, path, state: state, mutation: .path(bad), rejection: .notFound)
  }

  /// The body, header and query placements of a string value. `textBad` is the text that must be refused in all
  /// three places, or `nil` to remove the header and the query parameter instead.
  static func stringCases(
    _ slug: String,
    _ value: PactValue,
    bodyBad: String,
    textBad: String?,
    includingQuery: Bool = true,
    state: Interaction.ProviderState? = nil
  ) -> [Case] {
    var cases = [
      bodyCase(slug, value, bad: bodyBad, state: state),
      headerCase(slug, value, bad: textBad, state: state),
    ]
    if includingQuery {
      cases.append(queryCase(slug, value, bad: textBad.map { [$0] }, state: state))
    }
    return cases
  }

  /// A JSON string, as the text of a replacement body.
  static func quoted(_ text: String) -> String {
    "\"" + text + "\""
  }

  /// An exchange whose request is refused because its path no longer exists.
  static func unreachable(_ interaction: Interaction, path: String) -> Exchange {
    Exchange(interaction: interaction, mutation: .path(path + "x"), rejection: .notFound)
  }

  // MARK: - Running a case

  /// What the pact says a request for one interaction looks like, read back from the core.
  struct Example: Sendable {
    struct Parameter: Sendable {
      var name: String
      var values: [String]
    }

    var method: String
    var path: String
    var query: [Parameter]
    var headers: [String: String]
    var body: ExactJSON?
    /// The status that the reply must have.
    var status: Int

    /// The path and the query string, percent-encoded as the 1.x recorder did.
    var target: String {
      let pairs = query.sorted { $0.name < $1.name }.flatMap { parameter in
        parameter.values.map { parameter.name + "=" + Self.encode($0) }
      }
      return pairs.isEmpty ? path : path + "?" + pairs.joined(separator: "&")
    }

    private static func encode(_ text: String) -> String {
      var allowed = CharacterSet.alphanumerics
      allowed.insert(charactersIn: "-._~")
      return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// The examples in a pact file, by interaction description.
    static func read(from data: Data) throws(GoldenError) -> [String: Example] {
      let pact: ExactJSON
      do throws(ExactJSONError) {
        pact = try ExactJSON.parse(data)
      } catch {
        throw .json(error)
      }
      guard let interactions = pact["interactions"]?.items else {
        throw .snapshot("the pact file has no interactions")
      }
      var examples: [String: Example] = [:]
      for interaction in interactions {
        guard let description = interaction["description"]?.string,
          let request = interaction["request"],
          let method = request["method"]?.string
        else {
          throw .snapshot("an interaction of the pact file has no description or no request method")
        }
        var query: [Parameter] = []
        for member in request["query"]?.members ?? [] {
          query.append(Parameter(name: member.key, values: member.value.texts))
        }
        var headers: [String: String] = [:]
        for member in request["headers"]?.members ?? [] {
          headers[member.key] = member.value.texts.joined(separator: ", ")
        }
        guard let path = request["path"]?.string else {
          throw .snapshot("the interaction '\(description)' of the pact file has no request path")
        }
        guard let status = interaction["response"]?["status"]?.int else {
          throw .snapshot("the interaction '\(description)' of the pact file has no response status")
        }
        examples[description] = Example(
          method: method,
          path: path,
          query: query,
          headers: headers,
          body: request["body"],
          status: status
        )
      }
      return examples
    }

    func applying(_ mutation: Mutation) throws(ExactJSONError) -> Example {
      var changed = self
      switch mutation {
      case .body(let steps, let json):
        let replacement = try ExactJSON.parse(Data(json.utf8))
        guard let body else { throw .location("the interaction has no request body to change") }
        changed.body = try body.replacing(at: steps, with: replacement)
      case .header(let name, let value):
        changed.headers = headers.filter { $0.key.lowercased() != name.lowercased() }
        if let value { changed.headers[name] = value }
      case .query(let name, let values):
        changed.query.removeAll { $0.name == name }
        if let values { changed.query.append(Parameter(name: name, values: values)) }
      case .path(let path):
        changed.path = path
      }
      return changed
    }
  }

  /// Runs one golden case against the real Pact core. Returns the pact file that the passing run wrote.
  ///
  /// 1. The interactions are served and every example request is sent. Each reply must have the status that
  ///    the pact gives, and the run must pass.
  /// 2. For each exchange, a fresh run sends the example request of every other interaction, and the mutated
  ///    request of this one. The run must throw `verificationFailed` with the rejection of the exchange, and write
  ///    no file.
  /// 3. When `PACTSWIFT_GOLDEN_OUTPUT` names a directory, the file of step 1 is written there under the golden name.
  @discardableResult
  static func run(_ golden: Case, sourceLocation: SourceLocation = #_sourceLocation) async throws -> Data {
    let written = try await matchingRun(golden, sourceLocation: sourceLocation)
    for index in golden.exchanges.indices {
      try await refusedRun(golden, index: index, sourceLocation: sourceLocation)
    }
    try writeOutput(written, named: golden.file, sourceLocation: sourceLocation)
    return written
  }

  private static func fileName(_ golden: Case) -> String {
    "\(golden.consumer)-\(golden.provider).json"
  }

  private static func withDirectories<T>(_ body: (URL, URL) async throws -> T) async throws -> T {
    try await withTemporaryDirectory { directory in
      try await withTemporaryDirectory { scratch in
        try await body(directory, scratch)
      }
    }
  }

  /// Writes a snapshot of the pact into `scratch`, which is not the directory of the run, and reads it back.
  private static func readExamples(
    of server: MockServer,
    in scratch: URL,
    golden: Case
  ) async throws -> [String: Example] {
    try await RunningServer.writePact(port: server.port, to: scratch.path)
    let data = try Data(contentsOf: scratch.appending(path: fileName(golden)))
    return try Example.read(from: data)
  }

  private static func exampleOf(
    _ interaction: Interaction,
    in examples: [String: Example]
  ) throws(GoldenError) -> Example {
    guard let example = examples[interaction.description] else {
      throw .snapshot("the pact file has no interaction '\(interaction.description)'")
    }
    return example
  }

  private static func deliver(_ example: Example, to server: MockServer) async throws -> HTTPReply {
    try await call(
      server,
      example.target,
      method: example.method,
      headers: example.headers,
      body: example.body?.compactText
    )
  }

  private static func matchingRun(_ golden: Case, sourceLocation: SourceLocation) async throws -> Data {
    let interactions = golden.exchanges.map { $0.interaction }
    return try await withDirectories { (directory: URL, scratch: URL) async throws -> Data in
      try await makePact(directory, consumer: golden.consumer, provider: golden.provider)
        .run(interactions) { server in
          let examples = try await readExamples(of: server, in: scratch, golden: golden)
          for interaction in interactions {
            let probe = try exampleOf(interaction, in: examples)
            let reply = try await deliver(probe, to: server)
            #expect(
              reply.status == probe.status,
              "\(golden.file): '\(interaction.description)' got status \(reply.status), expected \(probe.status)",
              sourceLocation: sourceLocation
            )
          }
        }
      return try Data(contentsOf: directory.appending(path: fileName(golden)))
    }
  }

  private static func refusedRun(
    _ golden: Case,
    index: Int,
    sourceLocation: SourceLocation
  ) async throws {
    let exchange = golden.exchanges[index]
    let interactions = golden.exchanges.map { $0.interaction }
    try await withDirectories { (directory: URL, scratch: URL) async throws -> Void in
      let error = await thrownPactError(
        {
          try await makePact(directory, consumer: golden.consumer, provider: golden.provider)
            .run(interactions) { server in
              let examples = try await readExamples(of: server, in: scratch, golden: golden)
              for (position, interaction) in interactions.enumerated() {
                var probe = try exampleOf(interaction, in: examples)
                if position == index { probe = try probe.applying(exchange.mutation) }
                _ = try await deliver(probe, to: server)
              }
            }
        },
        sourceLocation: sourceLocation
      )
      guard case .verificationFailed(let failure)? = error, failure.bodyError == nil else {
        Issue.record(
          "\(golden.file): '\(exchange.interaction.description)': expected verificationFailed, got \(String(describing: error))",
          sourceLocation: sourceLocation
        )
        return
      }
      let mismatches = failure.mismatches
      switch exchange.rejection {
      case .detail(let type):
        // The detail must be of the expected type and name the part that the mutation changed.
        #expect(
          mismatches.flatMap { $0.details }.contains { $0.type == type && names($0, exchange.mutation) },
          "\(golden.file): '\(exchange.interaction.description)': expected a \(type) at \(exchange.mutation), got \(mismatches)",
          sourceLocation: sourceLocation
        )
      case .notFound:
        // The request that was not found must be the one with the mutated path.
        let mutated: String?
        if case .path(let path) = exchange.mutation { mutated = path } else { mutated = nil }
        #expect(
          mismatches.contains { $0.kind == .requestNotFound && $0.path == mutated },
          "\(golden.file): '\(exchange.interaction.description)': expected request-not-found for \(String(describing: mutated)), got \(mismatches)",
          sourceLocation: sourceLocation
        )
      }
      #expect(
        !FileManager.default.fileExists(atPath: directory.appending(path: fileName(golden)).path),
        "\(golden.file): a refused run wrote a pact file",
        sourceLocation: sourceLocation
      )
    }
  }

  /// Whether a mismatch detail is about the part that `mutation` changed: the header, the query parameter, or a
  /// body location at or below the changed one.
  private static func names(_ detail: PactError.Mismatch.Detail, _ mutation: Mutation) -> Bool {
    switch mutation {
    case .header(let name, _):
      return detail.key?.lowercased() == name.lowercased()
    case .query(let name, _):
      return detail.parameter == name
    case .body(let steps, _):
      guard let path = detail.path else { return false }
      return path.hasPrefix(jsonPath(steps))
    case .path:
      return true
    }
  }

  private static func jsonPath(_ steps: [Step]) -> String {
    var path = "$"
    for step in steps {
      switch step {
      case .key(let key): path += "." + key
      case .index(let index): path += "[\(index)]"
      }
    }
    return path
  }

  private static func writeOutput(_ data: Data, named name: String, sourceLocation: SourceLocation) throws {
    guard let path = ProcessInfo.processInfo.environment["PACTSWIFT_GOLDEN_OUTPUT"], !path.isEmpty else { return }
    guard path.hasPrefix("/") else {
      Issue.record("PACTSWIFT_GOLDEN_OUTPUT must be an absolute path, got '\(path)'", sourceLocation: sourceLocation)
      return
    }
    let directory = URL(filePath: path, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try data.write(to: directory.appending(path: name))
  }
}
