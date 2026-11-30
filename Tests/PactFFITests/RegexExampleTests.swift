@testable import PactFFI
import Testing

@Test func generatesAnExampleForARegex() throws {
  let example = try #require(RegexExample.generate(matching: #"\d{3}"#))
  #expect(example.count == 3)
  #expect(example.allSatisfy { $0.isASCII && $0.isNumber })
}

@Test func invalidRegexGivesNil() {
  #expect(RegexExample.generate(matching: "(") == nil)
}

@Test func nulInPatternGivesNil() {
  #expect(RegexExample.generate(matching: "a\0b") == nil)
}

/// The core parses with Unicode off, so `.` is not valid in its UTF-8 mode.
@Test func dotPatternGivesNil() {
  #expect(RegexExample.generate(matching: ".+") == nil)
}

@Test func negatedClassGivesNil() {
  #expect(RegexExample.generate(matching: "[^/]+") == nil)
}
