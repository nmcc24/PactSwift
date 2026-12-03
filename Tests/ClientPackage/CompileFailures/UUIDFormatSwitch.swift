// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over UUIDFormat, without `@unknown default`. UUIDFormat is @nonexhaustive (SE-0487),
// so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: UUIDFormat) -> Int {
  switch value {
  case .simple: 1
  case .lowercaseHyphenated: 2
  case .uppercaseHyphenated: 3
  case .urn: 4
  }
}
