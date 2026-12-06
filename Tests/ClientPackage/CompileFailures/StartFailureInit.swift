// expect-error: (inaccessible due to 'package' protection level|cannot be constructed|no accessible initializers)
import PactSwift

// Only PactSwift creates a `StartFailure`: its initialiser is `package`, so a client cannot call it.
func make() -> PactError.StartFailure {
  PactError.StartFailure(code: -3, message: "m")
}
