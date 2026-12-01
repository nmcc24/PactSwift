import Foundation
import PactSwift
import Testing

private let consumerName = "sanity-consumer"
private let providerName = "sanity-provider"

private struct RuleExpectation: Sendable {
  var description: String
  var part: String
  var paths: Set<String>
}

private struct GeneratorExpectation: Sendable {
  var description: String
  var part: String
  var path: String
  var fields: [String: String]
}

private struct ContractScenario: Sendable {
  var interactions: [Interaction]
  /// Sends every request, each with `#expect(status == 200)`.
  var send: @Sendable (MockServer) async throws -> Void
  var rules: [RuleExpectation] = []
  var generators: [GeneratorExpectation] = []
}

/// A GET that must answer 200.
private func expectOK(
  _ server: MockServer,
  _ path: String,
  method: String = "GET",
  headers: [String: String] = [:],
  body: String? = nil
) async throws {
  let reply = try await call(server, path, method: method, headers: headers, body: body)
  #expect(reply.status == 200, "\(method) \(path) answered \(reply.status)")
}

private let animalsBody: PactValue = [
  "animals": .eachLike(["children": .eachLike(.like("Mary"), min: 0)])
]

private let animalsPaths: Set<String> = ["$.animals", "$.animals[*].children", "$.animals[*].children[*]"]

private func animals(_ description: String, path: String) -> Interaction {
  Interaction(description)
    .given("animals have children")
    .withRequest(method: .get, path: PactValue.string(path))
    .willRespondWith(status: 200, body: animalsBody)
}

private enum Scenarios {
  static let bugExample: ContractScenario = {
    let explicitArray: PactValue = [
      .like("explicit_array_value_one"),
      .like(1),
      .integerLike(936),
      .decimalLike(123.23),
      .regex(#"\d{4}-\d{2}-\d{2}"#, example: "2021-05-17"),
      .includes(["in", "array"], generate: "Included in explicit array"),
    ]
    let objectOfArrays: PactValue = [
      "key_string": .like("String value"),
      "key_int": .integerLike(123),
      "key_for_matcher_array": .eachLike(.like("matcher_array_value")),
      "key_for_explicit_array": explicitArray,
      "key_for_datetime_expression": .dateTimeExpression("today +1 day", format: "yyyy-MM-dd"),
    ]
    let body: PactValue = [
      "array_of_objects": .eachLike(objectOfArrays),
      "array_of_strings": .eachLike(.like("A string")),
      "includes_like": .includes(["included"], generate: "Value _included_ is included in this string"),
    ]
    return ContractScenario(
      interactions: [
        Interaction("bug example")
          .given("some state")
          .withRequest(method: .get, path: "/bugfix")
          .willRespondWith(status: 200, body: body)
      ],
      send: { server in try await expectOK(server, "/bugfix") },
      rules: [
        RuleExpectation(
          description: "bug example",
          part: "response",
          paths: [
            "$.array_of_objects",
            "$.array_of_objects[*].key_for_explicit_array[0]",
            "$.array_of_objects[*].key_for_explicit_array[1]",
            "$.array_of_objects[*].key_for_explicit_array[2]",
            "$.array_of_objects[*].key_for_explicit_array[3]",
            "$.array_of_objects[*].key_for_explicit_array[4]",
            "$.array_of_objects[*].key_for_matcher_array",
            "$.array_of_objects[*].key_for_matcher_array[*]",
            "$.array_of_objects[*].key_int",
            "$.array_of_objects[*].key_string",
            "$.array_of_strings",
            "$.array_of_strings[*]",
            "$.includes_like",
          ])
      ]
    )
  }()

  static let animalsWithChildren = ContractScenario(
    interactions: [animals("a request for animals with children", path: "/animals")],
    send: { server in try await expectOK(server, "/animals") },
    rules: [RuleExpectation(description: "a request for animals with children", part: "response", paths: animalsPaths)]
  )

  static let twoInteractionsInOneRun = ContractScenario(
    interactions: [
      animals("a request for animals with children, first of two", path: "/animals1"),
      animals("a request for animals with Children", path: "/animals2"),
    ],
    send: { server in
      async let first: Void = expectOK(server, "/animals1")
      async let second: Void = expectOK(server, "/animals2")
      try await first
      try await second
    },
    rules: [
      RuleExpectation(
        description: "a request for animals with children, first of two", part: "response", paths: animalsPaths),
      RuleExpectation(description: "a request for animals with Children", part: "response", paths: animalsPaths),
    ]
  )

  static let eachLikeAtTheRoot = ContractScenario(
    interactions: [
      Interaction("a request for roles with sub-roles")
        .given("roles have sub-rules")
        .withRequest(method: .get, path: "/roles")
        .willRespondWith(
          status: 200,
          body: .eachLike([
            "id": .regex(
              "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}",
              example: "1234abcd-1234-abcf-12ab-abcdef1234567")
          ]))
    ],
    send: { server in try await expectOK(server, "/roles") },
    rules: [RuleExpectation(description: "a request for roles with sub-roles", part: "response", paths: ["$[*].id"])]
  )

  static let writesMatchersAndGenerators: ContractScenario = {
    let arrayOfArrays: PactValue = .eachLike([
      .like("array_value"),
      .regex(#"\d{4}-\d{2}-\d{2}"#, example: "2021-05-15"),
      .randomUUID(format: .uppercaseHyphenated),
      .eachLike(["3rd_level_nested": .eachLike(.integerLike(369), count: 2)]),
    ])
    let regexArray: PactValue = .eachLike([
      "regex_key": .eachLike(.regex(#"\d{4}"#, example: "1235"), min: 2),
      "regex_nested_object": .eachLike(["regex_nested_key": .regex(#"\d{8}"#, example: "12345678")]),
    ])
    let body: PactValue = [
      "foo": .like("bar"),
      "baz": .eachLike(123, min: 1, max: 5, count: 3),
      "array_of_arrays": arrayOfArrays,
      "regex_array": regexArray,
      "enum_value": .oneOf(["night", "morning", "mid-day", "afternoon", "evening"]),
    ]
    return ContractScenario(
      interactions: [
        Interaction("Request for list of users")
          .given("users exist")
          .withRequest(method: .get, path: "/users")
          .willRespondWith(status: 200, body: body)
      ],
      send: { server in try await expectOK(server, "/users") },
      generators: [
        GeneratorExpectation(
          description: "Request for list of users",
          part: "response",
          path: "$.array_of_arrays[*][2]",
          fields: ["type": "Uuid", "format": "upper-case-hyphenated"])
      ]
    )
  }()

  static let explicitArrayAtTheRoot = ContractScenario(
    interactions: [
      Interaction("Request for an explicit array")
        .given("array exist")
        .withRequest(method: .get, path: .regex(#"^/arrays/e\w+$"#, example: "/arrays/explicit"))
        .willRespondWith(
          status: 200,
          body: [
            ["id": .like(19_231_421)],
            ["id": .like(49_817_231)],
          ])
    ],
    send: { server in try await expectOK(server, "/arrays/explicit") }
  )

  static let matcherInRequestBodyAndProviderStatePath = ContractScenario(
    interactions: [
      Interaction("Request for list of users in state")
        .given("users in that state exist")
        .withRequest(
          method: .post,
          path: .fromProviderState("/users/state/${stateIdentifier}", example: "/users/state/nsw"),
          body: ["foo": .like("bar")]
        )
        .willRespondWith(
          status: 200,
          body: [
            "identifier": .fromProviderState("userId", example: 100),
            "randomCode": .fromProviderState("rndCode", example: "some-random-code"),
            "foo": .like("bar"),
            "baz": .like("qux"),
          ])
    ],
    send: { server in
      try await expectOK(
        server, "/users/state/nsw", method: "POST",
        headers: ["Content-Type": "application/json"], body: #"{"foo": "bar"}"#)
    },
    rules: [RuleExpectation(description: "Request for list of users in state", part: "request", paths: ["$.foo"])]
  )

  static let twoMatchersOfTheSameType = ContractScenario(
    interactions: [
      Interaction("Request for a simple object")
        .given("data exists")
        .withRequest(method: .get, path: "/users/data")
        .willRespondWith(status: 200, body: ["identifier": .like(1), "group_identifier": .like(1)])
    ],
    send: { server in try await expectOK(server, "/users/data") },
    rules: [
      RuleExpectation(
        description: "Request for a simple object", part: "response", paths: ["$.identifier", "$.group_identifier"])
    ]
  )

  static let nestedEachKeyLike: ContractScenario = {
    let bundle: PactValue = [
      "description": .like("someDescription"),
      "referencedArticles": .eachLike(["bundleId": .like("someId")]),
    ]
    let variant: PactValue = ["bundles": .eachKeyLike(["001-A": bundle])]
    let body: PactValue = ["articles": .eachLike(["variants": .eachKeyLike(["001": variant])])]
    return ContractScenario(
      interactions: [
        Interaction("Request for an object with wildcard matchers")
          .given("keys in response itself are ignored")
          .withRequest(method: .get, path: "/articles/nested/keyLikeMatcher")
          .willRespondWith(status: 200, body: body)
      ],
      send: { server in try await expectOK(server, "/articles/nested/keyLikeMatcher") },
      rules: [
        RuleExpectation(
          description: "Request for an object with wildcard matchers",
          part: "response",
          paths: [
            "$.articles",
            "$.articles[*].variants.*",
            "$.articles[*].variants.*.bundles.*",
            "$.articles[*].variants.*.bundles.*.description",
            "$.articles[*].variants.*.bundles.*.referencedArticles",
            "$.articles[*].variants.*.bundles.*.referencedArticles[*].bundleId",
          ])
      ]
    )
  }()

  static let eachKeyLike = ContractScenario(
    interactions: [
      Interaction("Request for a simpler object with wildcard matchers")
        .given("keys in response itself are ignored")
        .withRequest(method: .get, path: "/articles/simpler/keyLikeMatcher")
        .willRespondWith(
          status: 200,
          body: .eachKeyLike([
            "abc": ["field1": .like("value1"), "field2": .integerLike(123)],
            "xyz": ["field1": .like("value2"), "field2": .integerLike(456)],
          ]))
    ],
    send: { server in try await expectOK(server, "/articles/simpler/keyLikeMatcher") },
    rules: [
      RuleExpectation(
        description: "Request for a simpler object with wildcard matchers",
        part: "response",
        paths: ["$.*", "$.*.field1", "$.*.field2"])
    ]
  )

  /// The scenarios of rows 30 to 39, in the order of the 1.x tests.
  static let all: [ContractScenario] = [
    bugExample, animalsWithChildren, twoInteractionsInOneRun, eachLikeAtTheRoot, writesMatchersAndGenerators,
    explicitArrayAtTheRoot, matcherInRequestBodyAndProviderStatePath, twoMatchersOfTheSameType, nestedEachKeyLike,
    eachKeyLike,
  ]
}

private func runScenario(_ scenario: ContractScenario, in directory: URL) async throws {
  try await makePact(directory, consumer: consumerName, provider: providerName, mode: .resetOnFirstWrite)
    .run(scenario.interactions) { server in
      try await scenario.send(server)
    }
}

/// The 1.x tearDown checks of one scenario, on a pact file.
private func check(_ scenario: ContractScenario, in file: TestJSON) {
  for interaction in scenario.interactions {
    #expect(file.interaction(interaction.description) != nil, "\(interaction.description) is not in the pact file")
  }
  for rule in scenario.rules {
    guard let interaction = file.interaction(rule.description) else {
      Issue.record("\(rule.description) is not in the pact file")
      continue
    }
    let actual = interaction.bodyRulePaths(rule.part)
    #expect(
      rule.paths.isSubset(of: actual),
      "missing \(rule.paths.subtracting(actual).sorted()) in \(actual.sorted()) of \(rule.description)")
  }
  for expectation in scenario.generators {
    guard let interaction = file.interaction(expectation.description) else {
      Issue.record("\(expectation.description) is not in the pact file")
      continue
    }
    let generator = interaction.bodyGenerator(expectation.part, at: expectation.path)
    #expect(generator != nil, "no generator at \(expectation.path) of \(expectation.description)")
    for (field, value) in expectation.fields {
      #expect(generator?[field]?.string == value, "\(field) of the generator at \(expectation.path)")
    }
  }
}

/// Runs one scenario into its own directory and checks the file it wrote.
private func verify(_ scenario: ContractScenario) async throws {
  try await withTemporaryDirectory { directory in
    try await runScenario(scenario, in: directory)
    let file = try readPact(in: directory, consumer: consumerName, provider: providerName)
    check(scenario, in: file)
  }
}

@Suite("PactContract") struct PactContractTests {
  @Test("testBugExample") func bugExample() async throws {
    try await verify(Scenarios.bugExample)
  }

  @Test("testExample_AnimalsWithChildren") func animalsWithChildren() async throws {
    try await verify(Scenarios.animalsWithChildren)
  }

  @Test("testExample_AnimalsWithChildrenMultipleInteractionsInOneTest")
  func twoInteractionsInOneRun() async throws {
    try await verify(Scenarios.twoInteractionsInOneRun)
  }

  @Test("testExample_ArrayOnRoot") func eachLikeAtTheRoot() async throws {
    try await verify(Scenarios.eachLikeAtTheRoot)
  }

  @Test("testPactContract_WritesMatchersAndGenerators") func writesMatchersAndGenerators() async throws {
    try await verify(Scenarios.writesMatchersAndGenerators)
  }

  @Test("testPactContract_ArrayAsRoot") func explicitArrayAtTheRoot() async throws {
    try await verify(Scenarios.explicitArrayAtTheRoot)
  }

  @Test("testPactContract_WithMatcherInRequestBody") func matcherInRequestBodyAndProviderStatePath() async throws {
    try await verify(Scenarios.matcherInRequestBodyAndProviderStatePath)
  }

  @Test("testPactContract_WithTwoMatchersOfSameType") func twoMatchersOfTheSameType() async throws {
    try await verify(Scenarios.twoMatchersOfTheSameType)
  }

  @Test("testPactContract_WithEachKeyLikeMatcher") func nestedEachKeyLike() async throws {
    try await verify(Scenarios.nestedEachKeyLike)
  }

  @Test("testPactContract_WithSimplerEachKeyLikeMatcher") func eachKeyLike() async throws {
    try await verify(Scenarios.eachKeyLike)
  }

  /// The 1.x class tearDown: ten tests wrote into one file, which was then checked as a whole.
  @Test("PactContractTests tearDown") func theContractHoldsEveryInteraction() async throws {
    try await withTemporaryDirectory { directory in
      for scenario in Scenarios.all {
        try await runScenario(scenario, in: directory)
      }
      let file = try readPact(in: directory, consumer: consumerName, provider: providerName)
      let expected = [
        "Request for a simple object",
        "Request for a simpler object with wildcard matchers",
        "Request for an explicit array",
        "Request for an object with wildcard matchers",
        "Request for list of users",
        "Request for list of users in state",
        "a request for animals with Children",
        "a request for animals with children",
        "a request for animals with children, first of two",
        "a request for roles with sub-roles",
        "bug example",
      ]
      #expect(file["interactions"]?.items?.count == 11)
      #expect(file.interactionDescriptions == expected.sorted())
      #expect(file["metadata"]?["pactSpecification"]?["version"]?.string == "3.0.0")
      for scenario in Scenarios.all {
        check(scenario, in: file)
      }
    }
  }
}
