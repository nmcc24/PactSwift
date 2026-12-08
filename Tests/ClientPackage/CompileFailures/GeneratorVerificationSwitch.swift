// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over PactValue.GeneratorVerification, without `@unknown default`. PactValue.GeneratorVerification is
// @nonexhaustive (SE-0487), so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: PactValue.GeneratorVerification) -> Int {
  switch value {
  case .byType: 1
  case .exactExample: 2
  }
}
