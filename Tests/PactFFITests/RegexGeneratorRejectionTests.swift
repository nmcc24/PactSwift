@testable import PactFFI
import Testing

/// Patterns that reach NUL through a negated class without spelling it. The core's parser rejects them.
private let negatedClassPatterns: [String] = [
  #"[^\x01-\xFF]"#, #"[^[:^cntrl:]]"#, #"[[:^graph:]]"#, #"(?s-u:.)"#, #"[^\x01-\x7F]"#,
  #"[[:^print:]&&[\t-\r]]"#, #"[[:^print:]&&[^[:^ascii:]]]"#, #"[\t-\r[:^print:]--[\x01-\x7F]]"#,
]

@Suite("Generator patterns the core rejects", .timeLimit(.minutes(2)))
struct RegexGeneratorRejectionTests {
  #if os(macOS)
    /// Evidence, not protection: it shows the core does not abort on these patterns, in a child process. A core
    /// that stopped rejecting one of them would also abort the runner through the in-process tests below, so on a
    /// core bump run this test alone first (`swift test --filter noNegatedClassPatternAbortsTheProcess`).
    @Test(.disabled(if: FFIProbe.threadSanitizerIsLoaded, "an exit test aborts at startup under Thread Sanitizer"))
    func noNegatedClassPatternAbortsTheProcess() async {
      await #expect(processExitsWith: .success) {
        for pattern in negatedClassPatterns { _ = RegexExample.example(matching: pattern) }
      }
    }
  #endif

  @Test(arguments: negatedClassPatterns)
  func aNegatedClassThatReachesNULIsRejectedByTheCore(_ pattern: String) {
    #expect(!RegexExample.mayProduceNUL(pattern))
    guard case .failure(.rejected(let message)) = RegexExample.example(matching: pattern) else {
      Issue.record("expected the core to reject \(pattern)")
      return
    }
    #expect(message.contains("pattern can match invalid UTF-8"), "\(message)")
  }

  @Test func unicodeClassesAreRejectedByTheCore() {
    guard case .failure(.rejected(let message)) = RegexExample.example(matching: #"\p{Cc}"#) else {
      Issue.record("expected the core to reject \\p{Cc}")
      return
    }
    #expect(message.contains("Unicode not allowed here"), "\(message)")
  }

  @Test func theOtherOutcomes() throws {
    let text = try RegexExample.example(matching: #"\d{3}"#).get()
    #expect(text.count == 3)
    #expect(text.allSatisfy { $0.isASCII && $0.isNumber })
    #expect(RegexExample.example(matching: #"\x00"#) == .failure(.mayProduceNUL))
    #expect(RegexExample.example(matching: "a\0b") == .failure(.containsNUL))
  }
}
