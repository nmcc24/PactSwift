// expect-error: may have additional unknown values
import PactSwiftVerifier

// A client's exhaustive switch over ProviderVerifier.Options.PactsSource, without `@unknown default`. The enum is
// @nonexhaustive (SE-0487), so in another package this must not compile in the Swift 6 language mode.
func exhaustive(_ value: ProviderVerifier.Options.PactsSource) -> Int {
  switch value {
  case .broker: 1
  case .directories: 2
  case .files: 3
  case .urls: 4
  }
}
