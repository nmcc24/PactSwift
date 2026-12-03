// expect-error: may have additional unknown values
import PactSwiftVerifier

// A client's exhaustive switch over PactBroker.Authentication, without `@unknown default`. The enum is
// @nonexhaustive (SE-0487), so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: PactBroker.Authentication) -> Int {
  switch value {
  case .auth: 1
  case .token: 2
  }
}
