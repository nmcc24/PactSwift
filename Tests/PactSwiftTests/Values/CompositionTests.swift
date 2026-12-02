import Foundation
import PactSwift
import Testing

@Suite("Composition", .timeLimit(.minutes(2)))
struct CompositionTests {
  @Test func eachLikeOfAnObjectWithGenerators() throws {
    let value: PactValue = .eachLike([
      "count": .randomInt(min: 1, max: 9),
      "created": .randomDateTime(),
      "id": .randomUUID(),
      "state": .fromProviderState("${state}", example: "open"),
    ])
    let expected = [
      #"{"min":1,"pact:matcher:type":"type","value":[{"#,
      #""count":{"max":9,"min":1,"pact:generator:type":"RandomInt","pact:matcher:type":"integer","value":1},"#,
      #""created":{"format":"yyyy-MM-dd'T'HH:mm:ssXXX","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2020-09-13T12:26:40Z"},"#,
      #""id":{"format":"upper-case-hyphenated","pact:generator:type":"Uuid","pact:matcher:type":"regex","#,
      #""regex":"^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$","value":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"},"#,
      #""state":{"expression":"${state}","pact:generator:type":"ProviderState","pact:matcher:type":"type","value":"open"}"#,
      #"}]}"#,
    ].joined()
    #expect(try encoded(value) == expected)
  }

  @Test func likeOfEachLikeOfIntegerLike() throws {
    let text = try encoded(.like(.eachLike(.integerLike(5))))
    #expect(text == #"{"pact:matcher:type":"type","value":{"min":1,"pact:matcher:type":"type","value":[{"pact:matcher:type":"integer","value":5}]}}"#)
  }

  @Test func nestedEachKeyLike() throws {
    let text = try encoded(.eachKeyLike(["a": .eachKeyLike(["b": 1])]))
    #expect(text == #"{"pact:matcher:type":"values","value":{"a":{"pact:matcher:type":"values","value":{"b":{"pact:matcher:type":"type","value":1}}}}}"#)
  }

  @Test func includesInsideEachLike() throws {
    let text = try encoded(.eachLike(.includes(["a", "b"], combine: .or)))
    #expect(text == #"{"min":1,"pact:matcher:type":"type","value":[{"pact:matcher:type":"regex","regex":".*(a|b).*","value":"a b"}]}"#)
  }

  @Test func equalToWrapsAMatcher() throws {
    #expect(try encoded(.equalTo(.like(1))) == #"{"pact:matcher:type":"equality","value":{"pact:matcher:type":"type","value":1}}"#)
  }

  @Test func matchersInsideArraysAndObjects() throws {
    let value: PactValue = ["items": [.integerLike(1), .matchNull()], "id": .randomUUID(format: .simple)]
    let json = try parsed(value)
    #expect(json["items"]?.items?.count == 2)
    #expect(json["id"]?["pact:generator:type"]?.string == "Uuid")
  }

  @Test func copiesRepeatTheFirstElementsExample() throws {
    for source in allExampleSources() {
      let json = try parsed(.eachLike(.randomString(size: 8), count: 3), using: source)
      let items = try #require(json["value"]?.items)
      #expect(items.count == 3)
      #expect(items[1] == items[0]["value"])
      #expect(items[2] == items[0]["value"])

      let example = try TestJSON.parse(IntegrationJSON.example(.eachLike(.randomString(size: 8), count: 3), examples: source))
      let copies = try #require(example.items)
      #expect(copies.count == 3)
      #expect(Set(copies).count == 1)
    }
  }
}
