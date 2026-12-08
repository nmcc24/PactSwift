import Foundation
import PactSwift

// The 1.x cases that put one value in a body, header, query or path: plain values, matchers, matchers inside
// each other, and a matcher as the whole body.
extension Golden {
  // MARK: - Plain values, the baseline for every placement

  static let plainCases: [Case] = makePlainCases()

  private static func makePlainCases() -> [Case] {
    var cases: [Case] = []
    cases += stringCases("plainString", "plain text", bodyBad: quoted("other text"), textBad: "other text")
    cases.append(pathCase("plainString", "/golden/plainString/abc123", bad: "/golden/plainString/xyz789"))
    cases.append(queryCase("plainQueryMultiple", "first", bad: ["first", "second"], values: ["first", "second", "third"]))
    let array: PactValue = ["text", 1, 2.5, true, ["nested": "object"]]
    cases.append(bodyCase("plainArrayBody", array, bad: "2", at: [1], wraps: false))
    return cases
  }

  // MARK: - One case per 1.x matcher

  static let matcherCases: [Case] = makeMatcherCases()

  private static func makeMatcherCases() -> [Case] {
    var cases: [Case] = []
    cases += stringCases("somethingLike", .like("some text"), bodyBad: "1", textBad: nil)
    cases.append(bodyCase("integerLike", .integerLike(42), bad: "4.5"))
    cases.append(bodyCase("decimalLike", .decimalLike(12.5), bad: "99"))
    cases += stringCases("equalTo", .equalTo("fixed value"), bodyBad: quoted("other value"), textBad: "other value")
    cases.append(bodyCase("matchNull", .matchNull(), bad: "1"))

    let date: PactValue = .regex(#"^\d{4}-\d{2}-\d{2}$"#, example: "2020-04-27")
    cases += stringCases("regexLike", date, bodyBad: quoted("2020/04/27"), textBad: "2020/04/27")
    let regexPath: PactValue = .regex(#"^/golden/regexLike/\w+$"#, example: "/golden/regexLike/abc123")
    cases.append(pathCase("regexLike", regexPath, bad: "/golden/regexLike/abc-123"))

    cases.append(bodyCase("eachLike", .eachLike("element"), bad: "[]"))

    // 1.x records no query placement for IncludesLike.
    let janeAndPony: PactValue = .includes(["Jane", "pony"], generate: "Jane has a pony")
    cases += stringCases(
      "includesAnd", janeAndPony, bodyBad: quoted("Jane has a cat"), textBad: "Jane has a cat", includingQuery: false)
    let janeOrJohn: PactValue = .includes(["Jane", "John"], combine: .or, generate: "Jane has a pony")
    cases += stringCases(
      "includesOr", janeOrJohn, bodyBad: quoted("Mary has a pony"), textBad: "Mary has a pony", includingQuery: false)

    cases += stringCases("oneOf", .oneOf(["red", "green", "blue"]), bodyBad: quoted("purple"), textBad: "purple")

    // The key "abc" is an example key: every value of the map looks like the entry.
    let fields: PactValue = ["field1": .like("value1"), "field2": .integerLike(123)]
    cases.append(
      bodyCase(
        "eachKeyLike", .eachKeyLike(["abc": fields]),
        bad: #"{"xyz":{"field1":"v","field2":"x"}}"#))

    // A value that comes from a provider state parameter. The consumer's example is sent as it is.
    cases += stringCases(
      "fromProviderState", .fromProviderState("${userName}", example: "jane"),
      bodyBad: "1", textBad: nil, state: userState)
    let statePath: PactValue = .fromProviderState(
      "/golden/fromProviderState/${userId}", example: "/golden/fromProviderState/100")
    cases.append(pathCase("fromProviderState", statePath, bad: "/golden/fromProviderState/101", state: userState))
    cases.append(
      bodyCase(
        "fromProviderStateInt", .fromProviderState("${userId}", example: 100),
        bad: quoted("100"), state: userState))
    cases.append(
      bodyCase(
        "fromProviderStateDecimal", .fromProviderState("${price}", example: .decimal(price)),
        bad: quoted("9.95"), state: userState))
    cases.append(
      bodyCase(
        "fromProviderStateBool", .fromProviderState("${active}", example: true),
        bad: quoted("true"), state: userState))
    cases.append(
      bodyCase(
        "fromProviderStateDouble", .fromProviderState("${ratio}", example: 0.25),
        bad: quoted("0.25"), state: userState))

    // Examples that are not strings, in a body only.
    cases.append(bodyCase("somethingLikeInt", .like(42), bad: quoted("42")))
    cases.append(bodyCase("somethingLikeBool", .like(true), bad: quoted("true")))
    cases.append(bodyCase("equalToInt", .equalTo(7), bad: "8"))
    cases.append(bodyCase("oneOfInt", .oneOf([1, 2]), bad: "3"))
    return cases
  }

  // MARK: - Matchers inside each other

  static let nestedCases: [Case] = makeNestedCases()

  private static func makeNestedCases() -> [Case] {
    var cases: [Case] = []
    cases.append(bodyCase("eachLikeMin", .eachLike("element", min: 2, count: 3), bad: #"["element"]"#))
    cases.append(bodyCase("eachLikeMax", .eachLike("element", max: 3, count: 2), bad: #"["e","e","e","e"]"#))
    cases.append(bodyCase("eachLikeMinMax", .eachLike("element", min: 1, max: 4, count: 2), bad: "[]"))

    let user: PactValue = [
      "id": .integerLike(1),
      "name": .like("Jane"),
      "email": .regex(#"^[^@]+@[^@]+$"#, example: "jane@example.com"),
      "price": .decimalLike(1.5),
      "deleted": .matchNull(),
    ]
    cases.append(bodyCase("eachLikeObjects", .eachLike(user, min: 2, count: 2), bad: quoted("1"), at: ["value", 0, "id"]))

    let child: PactValue = ["age": .integerLike(7), "toys": .eachLike("ball", min: 0)]
    let parent: PactValue = ["name": .like("Jane"), "children": .eachLike(child, min: 1)]
    cases.append(
      bodyCase(
        "eachLikeNested", .eachLike(parent, max: 5),
        bad: quoted("7"), at: ["value", 0, "children", 0, "age"]))

    let exact = PactValue.GeneratorVerification.exactExample
    let generated: PactValue = [
      "id": .randomUUID(verification: exact),
      "count": .randomInt(min: 1, max: 9, verification: exact),
      "created": .randomDateTime(verification: exact),
      "state": .fromProviderState("${state}", example: "open"),
    ]
    cases.append(
      bodyCase(
        "eachLikeObjectsGenerators", .eachLike(generated, min: 1),
        bad: "1", at: ["value", 0, "state"], state: userState))

    let includes: PactValue = [
      "allOf": .includes(["Jane", "pony"], generate: "Jane has a pony"),
      "anyOf": .includes(["Jane", "John"], combine: .or, generate: "Jane has a pony"),
    ]
    cases.append(
      bodyCase(
        "eachLikeIncludes", .eachLike(includes, min: 1),
        bad: quoted("Mary has a pony"), at: ["value", 0, "anyOf"]))

    // 1.x replaced the key "lookup" with "*", so its rules covered every member of the object. 2.0 scopes the map
    // to "lookup" (D7).
    let owner: PactValue = ["name": .like("Jane"), "role": .oneOf(["admin", "user"])]
    let lookup: PactValue = .eachKeyLike(["code": .regex(#"^[A-Z]{2}\d{2}$"#, example: "AB12")])
    let mixed: PactValue = [
      "id": .integerLike(1),
      "tags": .eachLike("tag", min: 1, max: 3),
      "owner": owner,
      "lookup": lookup,
    ]
    cases.append(bodyCase("objectMixed", mixed, bad: #"{"other":"ab12"}"#, at: ["value", "lookup"]))
    return cases
  }

  // MARK: - A matcher as the whole body

  static let rootCases: [Case] = makeRootCases()

  private static func makeRootCases() -> [Case] {
    var cases: [Case] = []
    let fields: PactValue = ["id": .integerLike(1), "name": .like("Jane")]
    cases.append(bodyCase("rootSomethingLikeObject", .like(fields), bad: quoted("1"), at: ["id"], wraps: false))
    cases.append(bodyCase("rootSomethingLikeScalar", .like("plain text"), bad: "1", wraps: false))
    cases.append(bodyCase("rootIntegerLike", .integerLike(42), bad: "4.5", wraps: false))

    let point: PactValue = ["x": .integerLike(1), "y": .like("a")]
    cases.append(
      bodyCase("rootEachLikeObjects", .eachLike(point, min: 1, count: 2), bad: quoted("1"), at: [0, "x"], wraps: false))
    cases.append(bodyCase("rootEachLikeScalar", .eachLike("element", min: 2, count: 2), bad: #"["element"]"#, wraps: false))
    cases.append(
      bodyCase("rootEachLikeInteger", .eachLike(.integerLike(1), min: 1, count: 2), bad: "1.5", at: [1], wraps: false))

    // At the root, 1.x wrote `type` at `$` and no key replacement, which is what `like` writes. `eachKeyLike`
    // would put `type` and `integer` together on `$.*`, and the pact's own example would fail.
    let keyed: PactValue = ["field1": .like("value1"), "field2": .integerLike(123)]
    cases.append(bodyCase("rootEachKeyLike", .like(keyed), bad: quoted("123"), at: ["field2"], wraps: false))

    // A plain array: the rules are per index.
    let mixed: PactValue = [.integerLike(1), .like("a"), ["x": .integerLike(2)]]
    cases.append(bodyCase("rootArrayWithMatchers", mixed, bad: quoted("2"), at: [2, "x"], wraps: false))
    let objects: PactValue = [["id": .like(19231421)], ["id": .like(49817231)]]
    cases.append(bodyCase("rootArrayOfObjects", objects, bad: quoted("49817231"), at: [1, "id"], wraps: false))
    return cases
  }

  // MARK: - Arrays with matchers, eachLike with an array or a matcher as its element, like around containers

  static let containerCases: [Case] = makeContainerCases()

  private static func makeContainerCases() -> [Case] {
    var cases: [Case] = []
    let xs: PactValue = [.integerLike(1), .like("a"), .regex(#"^[A-Z]{2}\d{2}$"#, example: "AB12")]
    let ys: PactValue = [["z": .decimalLike(1.5)], ["z": .matchNull()]]
    let plain: PactValue = ["a", 1, true]
    let arrays: PactValue = ["x": xs, "y": ys, "plain": plain]
    cases.append(bodyCase("arrayWithMatchers", arrays, bad: quoted("ab12"), at: ["x", 2], wraps: false))

    let rows: PactValue = [[.integerLike(1), .integerLike(2)], [.like("a")]]
    cases.append(
      bodyCase("arrayNestedArrays", ["rows": rows], bad: quoted("2"), at: ["value", "rows", 0, 1]))

    let element: PactValue = ["a", .integerLike(1), .like("b")]
    cases.append(
      bodyCase("eachLikeArrayElement", .eachLike(element, min: 1, count: 2), bad: quoted("1"), at: ["value", 0, 1]))

    let pair: PactValue = [
      .eachLike(.integerLike(1)),
      .regex(#"\d{4}-\d{2}-\d{2}"#, example: "2021-05-15"),
    ]
    cases.append(bodyCase("eachLikeArrayOfArrays", .eachLike(pair), bad: quoted("15/05/2021"), at: ["value", 0, 1]))

    cases.append(bodyCase("eachLikeMatcherElement", .eachLike(.like("a")), bad: "1", at: ["value", 0]))
    cases.append(
      bodyCase("eachLikeIntegerElement", .eachLike(.integerLike(1), min: 2, count: 2), bad: "1.5", at: ["value", 1]))
    cases.append(
      bodyCase("eachLikeEachLike", .eachLike(.eachLike(.integerLike(1), min: 1), min: 1), bad: "[]", at: ["value", 0]))

    let owner: PactValue = .like(["name": .regex(#"^[A-Z]\w+$"#, example: "Jane")])
    let object: PactValue = .like([
      "id": .integerLike(1),
      "tags": .eachLike("tag", min: 1),
      "owner": owner,
      "plain": "text",
    ])
    cases.append(bodyCase("somethingLikeObject", object, bad: quoted("jane"), at: ["value", "owner", "name"]))

    // `like` rejects an array of two or more elements that holds matchers, so 1.x's `SomethingLike([...])`
    // is written as the plain array (D6).
    let tuple: PactValue = [.integerLike(1), .like("a"), ["k": .decimalLike(2.5)]]
    cases.append(bodyCase("somethingLikeArray", tuple, bad: quoted("1"), at: ["value", 0]))

    let items: PactValue = .like(["items": .eachLike(["id": .integerLike(1)], min: 1)])
    cases.append(bodyCase("somethingLikeEachLike", items, bad: "[]", at: ["value", "items"]))
    return cases
  }

  // MARK: - eachKeyLike nested, inside eachLike, and on two sibling keys

  static let eachKeyLikeCases: [Case] = makeEachKeyLikeCases()

  private static func makeEachKeyLikeCases() -> [Case] {
    var cases: [Case] = []
    // 1.x replaced the key "value" with "*", so the body is the map itself.
    let inner: PactValue = .eachKeyLike(["outer": ["inner": .integerLike(1)]])
    cases.append(
      bodyCase(
        "eachKeyLikeNested", .eachKeyLike(["value": inner]),
        bad: #"{"other":{"x":{"inner":"1"}}}"#, wraps: false))

    let lookup: PactValue = .eachKeyLike(["lookup": ["code": .like("AB")]])
    cases.append(
      bodyCase(
        "eachKeyLikeInEachLike", .eachLike(lookup, min: 1),
        bad: #"{"other":{"code":1}}"#, at: ["value", 0]))

    let siblings: PactValue = .eachKeyLike([
      "first": ["code": .like("AB")],
      "second": ["count": .integerLike(2)],
    ])
    cases.append(bodyCase("eachKeyLikeSiblings", siblings, bad: #"{"third":{"count":"2"}}"#))

    let tags: PactValue = .eachKeyLike(["byId": ["tags": .eachLike("tag", min: 1)]])
    cases.append(bodyCase("eachKeyLikeOfEachLike", tags, bad: #"{"other":{"tags":[]}}"#))
    return cases
  }

  // MARK: - Examples that are not strings, in headers and query

  static let nonStringCases: [Case] = makeNonStringCases()

  private static func makeNonStringCases() -> [Case] {
    var cases: [Case] = []
    cases.append(headerCase("headerQueryIntegerLike", .integerLike(42), bad: "4.5"))
    cases.append(headerCase("headerQueryDecimalLike", .decimalLike(12.5), bad: "twelve"))
    // 1.x writes the query example as the text "[42]" (a bug), and 2.0 writes 42 (D8).
    cases.append(headerCase("headerQuerySomethingLikeInt", .like(42), bad: nil))
    cases.append(queryCase("headerQuerySomethingLikeInt", .like(42), bad: nil))
    cases.append(headerCase("headerQueryEqualToInt", .equalTo(7), bad: "8"))
    return cases
  }
}
