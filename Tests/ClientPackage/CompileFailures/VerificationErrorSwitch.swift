// expect-error: may have additional unknown values
import PactSwiftVerifier

// A client's exhaustive switch over ProviderVerifier.VerificationError, without `@unknown default`. The enum is
// @nonexhaustive (SE-0487), so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: ProviderVerifier.VerificationError) -> Int {
  switch value {
  case .invalidOptions: 1
  case .verificationFailed: 2
  case .coreFailure: 3
  case .cancelled: 4
  }
}
