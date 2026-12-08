import Foundation
import PactSwiftVerifier

// Compile-only: never called. This is the broker configuration a provider's tests write, built from another package,
// so that CI (which builds this package with warnings as errors) fails when a change to PactBroker or
// PactBroker.ConsumerVersionSelector breaks a client: a changed parameter, a selector that needs `try`, or one that is no longer
// Hashable. The selector functions neither throw nor trap; their values are checked when `verify` runs.

func brokerWithEverySelector() -> PactBroker {
  PactBroker(
    url: URL(string: "https://broker.example.com")!,
    auth: .token(PactBroker.APIToken("a-broker-token")),
    providerName: "Users API",
    providerBranch: "main",
    consumerVersionSelectors: [
      .mainBranch(),
      .mainBranch(consumer: "web"),
      .branch("feature/login"),
      .branch("feature/login", consumer: "web"),
      .matchingBranch(),
      .matchingBranch(consumer: "web"),
      .deployedOrReleased(),
      .deployedOrReleased(consumer: "web"),
      .deployed(to: "production"),
      .deployed(to: "production", consumer: "web"),
      .released(in: "app-store"),
      .released(in: "app-store", consumer: "ios"),
    ],
    includePending: true,
    publishResults: .init(providerVersion: "1.2.3", buildURL: URL(string: "https://ci.example/1"))
  )
}

// The shortest call, with no provider tags, is not ambiguous with the deprecated initialiser that requires them.
func shortestBroker() -> PactBroker {
  PactBroker(url: URL(string: "https://broker.example.com")!, auth: .token(PactBroker.APIToken("t")), providerName: "P")
}

// A broker without authentication leaves out `auth:`, or passes nil.
func brokerWithoutAuthentication() -> PactBroker {
  PactBroker(url: URL(string: "https://broker.example.com")!, providerName: "P")
}

func brokerWithExplicitNoAuthentication() -> PactBroker {
  PactBroker(url: URL(string: "https://broker.example.com")!, auth: nil, providerName: "P")
}

// Provider tags are deprecated, removed in 3.0. The initialiser that takes them warns, and this package builds with
// warnings as errors, so the call sits in a function that is itself deprecated: that is how a client keeps a call
// until it migrates, and it pins that the deprecated initialiser still compiles from another package.
@available(*, deprecated, message: "Provider tags are deprecated.")
func brokerWithProviderTags() -> PactBroker {
  PactBroker(
    url: URL(string: "https://broker.example.com")!,
    auth: .token(PactBroker.APIToken("a-broker-token")),
    providerName: "Users API",
    providerBranch: "main",
    providerTags: ["main"],
    publishResults: .init(providerVersion: "1.2.3")
  )
}

// Hashable, from another package.
let selectorSet: Set<PactBroker.ConsumerVersionSelector> = [.mainBranch(), .matchingBranch()]

// A provider that verifies a pact which declares a Pact plugin allows it explicitly.
func optionsThatAllowPlugins() -> ProviderVerifier.Options {
  ProviderVerifier.Options(provider: .init(name: "P", port: 8080), pactsSource: .files([]), allowPlugins: true)
}
