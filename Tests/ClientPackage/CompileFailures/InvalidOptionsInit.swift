// expect-error: (inaccessible due to 'package' protection level|cannot be constructed|no accessible initializers)
import PactSwiftVerifier

// Only PactSwiftVerifier creates an `InvalidOptions`: its initialiser is `package`, so a client cannot call it.
func make() -> ProviderVerifier.VerificationError.InvalidOptions {
  ProviderVerifier.VerificationError.InvalidOptions(reason: "r")
}
