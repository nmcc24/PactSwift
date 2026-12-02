import Foundation
import Testing

@Suite("ExactJSON", .timeLimit(.minutes(2)))
struct ExactJSONTests {
  private func parse(_ text: String) throws -> ExactJSON {
    try ExactJSON.parse(Data(text.utf8))
  }

  @Test func numbersAndMembersKeepTheirText() throws {
    let text = #"{"a":[1,1.0,1e3,-0.5],"b":"x\"yé","c":null,"d":true}"#
    #expect(try parse(text).compactText == text)
  }

  @Test func aSurrogatePairBecomesOneCharacter() throws {
    let parsed = try parse(#""\ud83d\ude00""#)
    #expect(parsed == .string("\u{1F600}"))
    #expect(parsed.compactText == "\"\u{1F600}\"")
  }

  @Test func aLoneSurrogateThrows() {
    #expect(throws: ExactJSONError.self) {
      try parse(#""\ud83d""#)
    }
    #expect(throws: ExactJSONError.self) {
      try parse(#""\ude00""#)
    }
    #expect(throws: ExactJSONError.self) {
      try parse(#""\ud83dx""#)
    }
  }

  @Test func leadingZerosThrow() {
    #expect(throws: ExactJSONError.self) {
      try parse("01")
    }
    #expect(throws: ExactJSONError.self) {
      try parse("-01")
    }
  }

  @Test func controlCharactersAreEscaped() throws {
    let parsed = try parse(#""a\nb\u0001""#)
    #expect(parsed.compactText == #""a\u000ab\u0001""#)
  }

  @Test func replacingFollowsKeysAndIndexes() throws {
    let parsed = try parse(#"{"value":[{"id":1},{"id":2}]}"#)
    let changed = try parsed.replacing(at: ["value", 1, "id"], with: .string("2"))
    #expect(changed.compactText == #"{"value":[{"id":1},{"id":"2"}]}"#)
  }

  @Test func replacingNothingReplacesTheWholeValue() throws {
    let changed = try parse("[1]").replacing(at: [], with: .number("4.5"))
    #expect(changed == .number("4.5"))
  }

  @Test func replacingAtAMissingKeyThrows() throws {
    let parsed = try parse(#"{"value":1}"#)
    #expect(throws: ExactJSONError.self) {
      try parsed.replacing(at: ["other"], with: .null)
    }
  }

  @Test func replacingAtAMissingIndexThrows() throws {
    let parsed = try parse("[1]")
    #expect(throws: ExactJSONError.self) {
      try parsed.replacing(at: [3], with: .null)
    }
  }

  @Test func trailingTextThrows() {
    #expect(throws: ExactJSONError.self) {
      try parse("[1] x")
    }
  }

  @Test func anUnclosedStringThrows() {
    #expect(throws: ExactJSONError.self) {
      try parse(#"{"a":"b"#)
    }
  }

  @Test func theAccessorsReadWhatWasParsed() throws {
    let parsed = try parse(#"{"status":201,"items":["a",{"k":1.5}],"name":"n"}"#)
    #expect(parsed["status"]?.int == 201)
    #expect(parsed["status"]?.numberText == "201")
    #expect(parsed["name"]?.string == "n")
    #expect(parsed["items"]?.items?.count == 2)
    #expect(parsed["items"]?.items?.last?["k"]?.numberText == "1.5")
    #expect(parsed["items"]?.items?.last?["k"]?.int == nil)
    #expect(parsed.members?.map(\.key) == ["status", "items", "name"])
    #expect(parsed["missing"] == nil)
  }

  @Test func textsReadOneValueOrAList() throws {
    #expect(try parse(#""a""#).texts == ["a"])
    #expect(try parse(#"["a",1,true]"#).texts == ["a", "1", "true"])
  }
}
