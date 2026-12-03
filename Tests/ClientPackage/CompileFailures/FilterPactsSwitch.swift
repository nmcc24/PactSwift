// expect-error: may have additional unknown values
import PactSwiftVerifier

// A client's exhaustive switch over ProviderVerifier.Options.FilterPacts, without `@unknown default`. The enum is
// @nonexhaustive (SE-0487), so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: ProviderVerifier.Options.FilterPacts) -> Int {
  switch value {
  case .noState: 1
  case .states: 2
  case .descriptions: 3
  case .consumers: 4
  }
}
