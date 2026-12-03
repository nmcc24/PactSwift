// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over Mismatch.Kind, without `@unknown default`. Mismatch.Kind is @nonexhaustive
// (SE-0487), so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: Mismatch.Kind) -> Int {
  switch value {
  case .missingRequest: 1
  case .requestNotFound: 2
  case .requestMismatch: 3
  case .unknown: 4
  }
}
