@testable import PactFFI
import Testing

@Test(.timeLimit(.minutes(2))) func generatesAnExampleForARegex() throws {
  let example = try #require(RegexExample.generate(matching: #"\d{3}"#))
  #expect(example.count == 3)
  #expect(example.allSatisfy { $0.isASCII && $0.isNumber })
}

@Test(.timeLimit(.minutes(2))) func invalidRegexGivesNil() {
  #expect(RegexExample.generate(matching: "(") == nil)
}

@Test(.timeLimit(.minutes(2))) func nulInPatternGivesNil() {
  #expect(RegexExample.generate(matching: "a\0b") == nil)
}

/// The core parses with Unicode off, so `.` is not valid in its UTF-8 mode.
@Test(.timeLimit(.minutes(2))) func dotPatternGivesNil() {
  #expect(RegexExample.generate(matching: ".+") == nil)
}

@Test(.timeLimit(.minutes(2))) func negatedClassGivesNil() {
  #expect(RegexExample.generate(matching: "[^/]+") == nil)
}

/// Patterns that may produce a NUL character. The core would abort the process on each of them.
private let nulPatterns = [
  #"\x00"#, #"a\x00b"#, #"[\x00-\x1F]"#, #"\x{0}"#, #"\x{000}"#, #"\u0000"#, #"\u{0}"#, #"\U00000000"#, #"\0"#,
  "a[[:cntrl:]]", "[[:ascii:]]{3}",
  #"(?u)[^\x01-\x{10FFFF}]"#, #"(?u)\p{Cc}{5}"#, #"(?su).+"#, #"(?i-s:a)(?u:.)"#,
  #"(?x)\x0 0"#, #"(?x)\x{ 0 }"#, #"(?x)[\x0 0-\x1F]"#,
]

@Test(.timeLimit(.minutes(2)), arguments: nulPatterns)
func nulPatternIsRejectedBeforeTheCore(_ pattern: String) throws {
  // A miss must fail here, not reach the core, which would abort the whole test run.
  try #require(RegexExample.mayProduceNUL(pattern))
  #expect(RegexExample.generate(matching: pattern) == nil)
}

@Test(.timeLimit(.minutes(2)), arguments: [
  #"[a-c]{3}"#, #"\x01"#, #"\x{10}"#, #"\x0A"#, #"\u0041"#, #"\d{3}"#, #"\\x00"#, #"\\\\0"#,
  #"(?i)abc"#, #"(?-u)[a-z]"#, #"(?i-u:x)"#, #"(?P<name>a)"#, #"\(?u\)"#,
])
func patternWithoutNULIsNotFlagged(_ pattern: String) {
  #expect(!RegexExample.mayProduceNUL(pattern))
}

/// An escaped backslash is a literal: `\\x00` matches the four characters `\x00`, not NUL.
@Test(.timeLimit(.minutes(2))) func escapedBackslashReachesTheCore() {
  #expect(RegexExample.generate(matching: #"\\x00"#) == #"\x00"#)
}

#if os(macOS)
/// Why the check exists: without it the core panics in a function that has no panic guard, and the process
/// exits. Exit tests are not available on iOS. Under Thread Sanitizer every exit test's child aborts at startup,
/// which would pass this test for the wrong reason.
@Test(
  .timeLimit(.minutes(2)),
  .disabled(if: FFIProbe.threadSanitizerIsLoaded, "an exit test aborts at startup under Thread Sanitizer"))
func coreAbortsOnANULPatternWithoutTheCheck() async {
  await #expect(processExitsWith: .failure) {
    _ = RegexExample.generateWithoutNULCheck(matching: #"\x00"#)
  }
}
#endif
