// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over Transport, without `@unknown default`. Transport is @nonexhaustive (SE-0487), so
// in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: Transport) -> Int {
  switch value {
  case .http: 1
  case .https: 2
  }
}
