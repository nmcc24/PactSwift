// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over PactValue.UUIDFormat, without `@unknown default`. PactValue.UUIDFormat is @nonexhaustive (SE-0487),
// so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: PactValue.UUIDFormat) -> Int {
  switch value {
  case .simple: 1
  case .lowercaseHyphenated: 2
  case .uppercaseHyphenated: 3
  case .urn: 4
  }
}
