// expect-error: (inaccessible due to 'package' protection level|cannot be constructed|no accessible initializers)
import PactSwift

// Only PactSwift creates a `VerificationFailure`: its initialiser is `package`, so a client cannot call it.
func make() -> PactError.VerificationFailure {
  PactError.VerificationFailure(mismatches: [], bodyError: nil)
}
