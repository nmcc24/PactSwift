import Foundation
import PactSwift

// The 1.x scenarios, which hold several interactions in one pact file, and the contract file of 1.x's
// PactContractTests. For every interaction, the mutation breaks a rule of the request, or the path or the query
// where the request has no rule.
extension Golden {
  private static let jsonHeader: [String: PactValue] = ["Content-Type": "application/json"]

  static let scenarioCases: [Case] = [
    methodsAndStatuses(),
    providerStates(),
    requestOnlyMatchers(),
    generatorsScenario(),
    responseOnlyMatchers(),
  ]

  private static func scenario(_ slug: String, _ exchanges: [Exchange]) -> Case {
    Case(file: "\(slug)-scenario.json", consumer: slug, provider: "scenario", exchanges: exchanges)
  }

  /// Other methods and statuses, in one pact file.
  private static func methodsAndStatuses() -> Case {
    let base = "/golden/methodsAndStatuses"
    let create = Interaction("create a user")
      .withRequest(method: .post, path: .string(base + "/users"), headers: jsonHeader, body: ["name": .like("Jane")])
      .willRespondWith(
        status: 201, headers: jsonHeader,
        body: ["id": .integerLike(1), "name": .like("Jane")])
    let replace = Interaction("replace a user")
      .withRequest(
        method: .put, path: .string(base + "/users/1"), headers: jsonHeader,
        body: ["name": .like("Jane"), "age": .integerLike(30)]
      )
      .willRespondWith(status: 200, headers: jsonHeader, body: ["id": .integerLike(1)])
    let update = Interaction("update a user")
      .withRequest(
        method: .patch, path: .string(base + "/users/2"), headers: jsonHeader,
        body: ["age": .integerLike(31)]
      )
      .willRespondWith(
        status: 200, headers: jsonHeader,
        body: ["id": .integerLike(2), "age": .integerLike(31)])
    let remove = Interaction("delete a user")
      .withRequest(method: .delete, path: .string(base + "/users/3"))
      .willRespondWith(status: 204)
    let missing = Interaction("find a user that does not exist")
      .withRequest(method: .get, path: .string(base + "/users/4"))
      .willRespondWith(
        status: 404, headers: jsonHeader,
        body: ["error": .like("not found"), "code": .integerLike(404)])
    return scenario(
      "methodsAndStatuses",
      [
        Exchange(interaction: create, mutation: .body(at: ["name"], json: "1"), rejection: .body),
        Exchange(interaction: replace, mutation: .body(at: ["age"], json: quoted("30")), rejection: .body),
        Exchange(interaction: update, mutation: .body(at: ["age"], json: quoted("31")), rejection: .body),
        unreachable(remove, path: base + "/users/3"),
        unreachable(missing, path: base + "/users/4"),
      ])
  }

  /// `given("string")`, provider states with and without params, and several states on one interaction.
  private static func providerStates() -> Case {
    let base = "/golden/providerStates"
    let none = Interaction("without a state")
      .withRequest(method: .get, path: .string(base + "/none"))
      .willRespondWith(status: 200)
    let text = Interaction("with a state description")
      .given("a user exists")
      .withRequest(method: .get, path: .string(base + "/text"))
      .willRespondWith(status: 200)
    let one = Interaction("with one state and params")
      .given(Interaction.ProviderState("a user exists", params: ["userId": "100"]))
      .withRequest(method: .get, path: .string(base + "/one"))
      .willRespondWith(status: 200, body: ["id": .fromProviderState("${userId}", example: 100)])
    let several = Interaction("with several states and params")
      .given(
        Interaction.ProviderState("a user exists", params: ["userId": "100", "role": "admin"]),
        Interaction.ProviderState("the user has orders", params: ["count": "2"]),
        Interaction.ProviderState("the shop is open"))
      .withRequest(method: .get, path: .string(base + "/several"))
      .willRespondWith(status: 200)
    return scenario(
      "providerStates",
      [
        unreachable(none, path: base + "/none"),
        unreachable(text, path: base + "/text"),
        unreachable(one, path: base + "/one"),
        unreachable(several, path: base + "/several"),
      ])
  }

  /// Matchers only on the request: the response is plain.
  private static func requestOnlyMatchers() -> Case {
    let path: PactValue = .regex(
      #"^/golden/requestOnlyMatchers/\w+$"#, example: "/golden/requestOnlyMatchers/abc123")
    let body: PactValue = ["id": .integerLike(1), "tags": .eachLike("tag", min: 1)]
    let matchers = Interaction("matchers in the request")
      .withRequest(method: .post, path: path, query: ["q": [.like("x")]], headers: jsonHeader, body: body)
      .willRespondWith(status: 200, body: ["ok": true, "id": 1])
    return scenario(
      "requestOnlyMatchers",
      [Exchange(interaction: matchers, mutation: .body(at: ["id"], json: quoted("1")), rejection: .body)])
  }

  /// Example generators on both sides: in the request body and a request header, in the response body (inside
  /// eachLike too), and a string generator in the query.
  private static func generatorsScenario() -> Case {
    let exact = PactValue.GeneratorVerification.exactExample
    let requestHeaders: [String: PactValue] = [
      "Content-Type": "application/json",
      "X-Request-Id": .randomUUID(format: .lowercaseHyphenated, verification: exact),
    ]
    let order: PactValue = [
      "reference": .randomString(size: 8, verification: exact),
      "createdAt": .randomDateTime(verification: exact),
    ]
    let created: PactValue = [
      "id": .randomInt(min: 1, max: 99, verification: exact),
      "token": .randomHexadecimal(digits: 8, verification: exact),
      "date": .dateTime(format: "yyyy-MM-dd", example: fixedDate, verification: exact),
    ]
    let create = Interaction("create an order with generated values")
      .withRequest(
        method: .post, path: "/golden/generators/orders", headers: requestHeaders, body: order
      )
      .willRespondWith(status: 201, headers: jsonHeader, body: created)

    let item: PactValue = [
      "id": .randomUUID(verification: exact),
      "paid": .randomBool(verification: exact),
    ]
    let list = Interaction("list orders")
      .withRequest(
        method: .get, path: "/golden/generators/orders",
        query: ["cursor": [.randomHexadecimal(digits: 6, verification: exact)]]
      )
      .willRespondWith(status: 200, headers: jsonHeader, body: ["items": .eachLike(item, min: 1)])
    return scenario(
      "generators",
      [
        Exchange(
          interaction: create,
          mutation: .header("X-Request-Id", "00000000-0000-0000-0000-000000000000"),
          rejection: .header),
        Exchange(interaction: list, mutation: .query("cursor", ["zzzzzz"]), rejection: .query),
      ])
  }

  /// Matchers only on the response: the request is plain.
  private static func responseOnlyMatchers() -> Case {
    let headers: [String: PactValue] = ["Content-Type": "application/json", "X-Count": .integerLike(2)]
    let body: PactValue = ["items": .eachLike(["id": .integerLike(1)], min: 1), "total": .integerLike(1)]
    let matchers = Interaction("matchers in the response")
      .withRequest(method: .get, path: "/golden/responseOnlyMatchers/items", query: ["q": ["x"]])
      .willRespondWith(status: 200, headers: headers, body: body)
    return scenario(
      "responseOnlyMatchers",
      [Exchange(interaction: matchers, mutation: .query("q", ["y"]), rejection: .query)])
  }

  // MARK: - The contract file of 1.x's PactContractTests

  /// The 10 tests of 1.x's `PactContractTests` wrote 11 interactions into one file. 2.0 rejects the two that
  /// share a description and the same states, so the one at `/animals1` is renamed (D9).
  static let contractCases: [Case] = [contract()]

  private static func contract() -> Case {
    let exact = PactValue.GeneratorVerification.exactExample

    let explicit: PactValue = [
      .like("explicit_array_value_one"),
      .like(1),
      .integerLike(936),
      .decimalLike(123.23),
      .regex(#"\d{4}-\d{2}-\d{2}"#, example: "2021-05-17"),
      .includes(["in", "array"], generate: "Included in explicit array"),
    ]
    let objects: PactValue = .eachLike([
      "key_string": .like("String value"),
      "key_int": .integerLike(123),
      "key_for_matcher_array": .eachLike(.like("matcher_array_value")),
      "key_for_explicit_array": explicit,
      "key_for_datetime_expression": .dateTimeExpression("today +1 day", format: "yyyy-MM-dd", verification: exact),
    ])
    let bugBody: PactValue = [
      "array_of_objects": objects,
      "array_of_strings": .eachLike(.like("A string")),
      "includes_like": .includes(["included"], generate: "Value _included_ is included in this string"),
    ]
    let bugExample = Interaction("bug example")
      .given("some state")
      .withRequest(method: .get, path: "/bugfix")
      .willRespondWith(status: 200, body: bugBody)

    let animals: PactValue = ["animals": .eachLike(["children": .eachLike(.like("Mary"), min: 0)])]
    func animalsInteraction(_ description: String, path: String) -> Interaction {
      Interaction(description)
        .given("animals have children")
        .withRequest(method: .get, path: .string(path))
        .willRespondWith(status: 200, body: animals)
    }
    let firstAnimals = animalsInteraction("a request for animals with children", path: "/animals")
    let secondAnimals = animalsInteraction("a request for animals with children, first of two", path: "/animals1")
    let thirdAnimals = animalsInteraction("a request for animals with Children", path: "/animals2")

    let uuid = "1234abcd-1234-abcf-12ab-abcdef123456"
    let hexadecimal = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
    let roleBody: PactValue = .eachLike(["id": .regex(hexadecimal, example: uuid)])
    let roles = Interaction("a request for roles with sub-roles")
      .given("roles have sub-rules")
      .withRequest(method: .get, path: "/roles")
      .willRespondWith(status: 200, body: roleBody)

    let nested: PactValue = .eachLike(["3rd_level_nested": .eachLike(.integerLike(369), count: 2)])
    let arrayOfArrays: PactValue = .eachLike([
      .like("array_value"),
      .regex(#"\d{4}-\d{2}-\d{2}"#, example: "2021-05-15"),
      .randomUUID(format: .uppercaseHyphenated, verification: exact),
      nested,
    ])
    let regexObject: PactValue = [
      "regex_key": .eachLike(.regex(#"\d{4}"#, example: "1235"), min: 2),
      "regex_nested_object": .eachLike(["regex_nested_key": .regex(#"\d{8}"#, example: "12345678")]),
    ]
    let usersBody: PactValue = [
      "foo": .like("bar"),
      "baz": .eachLike(123, min: 1, max: 5, count: 3),
      "array_of_arrays": arrayOfArrays,
      "regex_array": .eachLike(regexObject),
      "enum_value": .oneOf(["night", "morning", "mid-day", "afternoon", "evening"]),
    ]
    let users = Interaction("Request for list of users")
      .given("users exist")
      .withRequest(method: .get, path: "/users")
      .willRespondWith(status: 200, body: usersBody)

    let explicitBody: PactValue = [["id": .like(19231421)], ["id": .like(49817231)]]
    let explicitArray = Interaction("Request for an explicit array")
      .given("array exist")
      .withRequest(
        method: .get, path: .regex(#"^/arrays/e\w+$"#, example: "/arrays/explicit")
      )
      .willRespondWith(status: 200, body: explicitBody)

    let statePath: PactValue = .fromProviderState("/users/state/${stateIdentifier}", example: "/users/state/nsw")
    let stateBody: PactValue = [
      "identifier": .fromProviderState("userId", example: 100),
      "randomCode": .fromProviderState("rndCode", example: "some-random-code"),
      "foo": .like("bar"),
      "baz": .like("qux"),
    ]
    let inState = Interaction("Request for list of users in state")
      .given("users in that state exist")
      .withRequest(method: .post, path: statePath, body: ["foo": .like("bar")])
      .willRespondWith(status: 200, body: stateBody)

    let simple = Interaction("Request for a simple object")
      .given("data exists")
      .withRequest(method: .get, path: "/users/data")
      .willRespondWith(status: 200, body: ["identifier": .like(1), "group_identifier": .like(1)])

    let description: PactValue = [
      "description": .like("someDescription"),
      "referencedArticles": .eachLike(["bundleId": .like("someId")]),
    ]
    let bundles: PactValue = .eachKeyLike(["001-A": description])
    let variants: PactValue = .eachKeyLike(["001": ["bundles": bundles]])
    let wildcardBody: PactValue = ["articles": .eachLike(["variants": variants])]
    let wildcard = Interaction("Request for an object with wildcard matchers")
      .given("keys in response itself are ignored")
      .withRequest(method: .get, path: "/articles/nested/keyLikeMatcher")
      .willRespondWith(status: 200, body: wildcardBody)

    let first: PactValue = ["field1": .like("value1"), "field2": .integerLike(123)]
    let second: PactValue = ["field1": .like("value2"), "field2": .integerLike(456)]
    let simplerBody: PactValue = .eachKeyLike(["abc": first, "xyz": second])
    let simpler = Interaction("Request for a simpler object with wildcard matchers")
      .given("keys in response itself are ignored")
      .withRequest(method: .get, path: "/articles/simpler/keyLikeMatcher")
      .willRespondWith(status: 200, body: simplerBody)

    return Case(
      file: "pactContractTests-sanity.json",
      consumer: "sanity-consumer",
      provider: "sanity-provider",
      exchanges: [
        unreachable(bugExample, path: "/bugfix"),
        unreachable(firstAnimals, path: "/animals"),
        unreachable(secondAnimals, path: "/animals1"),
        unreachable(thirdAnimals, path: "/animals2"),
        unreachable(roles, path: "/roles"),
        unreachable(users, path: "/users"),
        Exchange(interaction: explicitArray, mutation: .path("/arrays/x-1"), rejection: .notFound),
        Exchange(interaction: inState, mutation: .body(at: ["foo"], json: "1"), rejection: .body),
        unreachable(simple, path: "/users/data"),
        unreachable(wildcard, path: "/articles/nested/keyLikeMatcher"),
        unreachable(simpler, path: "/articles/simpler/keyLikeMatcher"),
      ])
  }
}
