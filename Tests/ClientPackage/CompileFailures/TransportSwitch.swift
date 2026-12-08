// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over Pact.Transport, without `@unknown default`. Pact.Transport is @nonexhaustive (SE-0487), so
// in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: Pact.Transport) -> Int {
  switch value {
  case .http: 1
  case .https: 2
  }
}
