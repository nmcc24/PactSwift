// expect-error: may have additional unknown values
import PactSwift

// A client's exhaustive switch over Interaction.Method, without `@unknown default`. Interaction.Method is @nonexhaustive (SE-0487),
// so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: Interaction.Method) -> Int {
  switch value {
  case .get: 1
  case .head: 2
  case .post: 3
  case .put: 4
  case .patch: 5
  case .delete: 6
  case .trace: 7
  case .connect: 8
  case .options: 9
  }
}
