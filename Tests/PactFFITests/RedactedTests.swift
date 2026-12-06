import Testing

@testable import PactFFI

private let secret = "s3cr3t-Value"

private func dumped(_ value: some Any) -> String {
  var text = ""
  dump(value, to: &text)
  return text
}

@Suite("Redacted", .timeLimit(.minutes(1)))
struct RedactedTests {
  @Test
  func redactedPrintsNothingOfTheSecret() {
    let value = Redacted(secret)
    let renderings = [
      value.description, value.debugDescription, String(describing: value), String(reflecting: value), dumped(value),
      "\(value)",
    ]
    for text in renderings {
      #expect(text.contains("<redacted>"), "\(text)")
      #expect(!text.contains(secret), "\(text)")
    }
    #expect(Mirror(reflecting: value).children.isEmpty)
  }

  @Test
  func redactedComparesBySecret() {
    #expect(Redacted("a") == Redacted("a"))
    #expect(Redacted("a") != Redacted("b"))
    #expect(Set([Redacted("a"), Redacted("a")]).count == 1)
  }

  @Test
  func aVerifierCallPrintsNoSecret() {
    let call = VerifierCall.urlSource(
      url: "http://h/p.json", username: "ci", password: Redacted(secret), token: Redacted(secret))
    for text in [String(describing: call), String(reflecting: call), dumped(call)] {
      #expect(!text.contains(secret), "\(text)")
    }
  }
}
