// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over PactError, without `@unknown default`. PactError is @nonexhaustive (SE-0487), so
// in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: PactError) -> Int {
  switch value {
  case .invalidPact: 1
  case .invalidInteraction: 2
  case .serverStartFailed: 3
  case .verificationFailed: 4
  case .pactFileWriteFailed: 5
  case .coreFailure: 6
  }
}
