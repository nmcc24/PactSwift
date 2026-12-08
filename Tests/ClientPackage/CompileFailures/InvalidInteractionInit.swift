// expect-error: (inaccessible due to 'package' protection level|cannot be constructed|no accessible initializers)
import PactSwift

// Only PactSwift creates an `InvalidInteraction`: its initialiser is `package`, so a client cannot call it.
func make() -> PactError.InvalidInteraction {
  PactError.InvalidInteraction(interactionDescription: "d", reason: "r")
}
