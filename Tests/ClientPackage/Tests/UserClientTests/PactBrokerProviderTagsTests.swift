import Foundation
import PactSwiftVerifier
import Testing

/// The deprecated `PactBroker` initialiser with `providerTags:`, called from another package. It is removed in 3.0, with
/// this file. The test is itself deprecated, so that its calls do not warn: this package builds with warnings as
/// errors.
@Suite(.timeLimit(.minutes(1))) struct PactBrokerProviderTagsTests {
  @available(*, deprecated, message: "Tests the deprecated initialiser with provider tags.")
  @Test func deprecatedInitialiserForwardsEveryArgument() {
    let url = URL(string: "https://broker.example.com")!
    let day = Date(timeIntervalSince1970: 1_700_000_000)
    let results = PactBroker.VerificationResults(providerVersion: "1.2.3", buildURL: URL(string: "https://ci.example/1"))
    let selectors: [PactBroker.ConsumerVersionSelector] = [.mainBranch(), .deployed(to: "production", consumer: "web")]

    let primary = PactBroker(
      url: url, auth: .token(.init("t")), providerName: "P", providerBranch: "main",
      consumerVersionSelectors: selectors, includePending: true, includeWIP: PactBroker.WIPPacts(since: day),
      publishResults: results)
    // Without tags, every other argument is forwarded: it equals the primary initialiser's broker.
    let withoutTags = PactBroker(
      url: url, auth: .token(.init("t")), providerName: "P", providerBranch: "main", providerTags: [],
      consumerVersionSelectors: selectors, includePending: true, includeWIP: PactBroker.WIPPacts(since: day),
      publishResults: results)
    #expect(withoutTags == primary)

    // The tags are forwarded too: they are the only difference.
    let withTags = PactBroker(
      url: url, auth: .token(.init("t")), providerName: "P", providerBranch: "main", providerTags: ["main"],
      consumerVersionSelectors: selectors, includePending: true, includeWIP: PactBroker.WIPPacts(since: day),
      publishResults: results)
    #expect(withTags != primary)
    #expect(withTags != PactBroker(
      url: url, auth: .token(.init("t")), providerName: "P", providerBranch: "main", providerTags: ["other"],
      consumerVersionSelectors: selectors, includePending: true, includeWIP: PactBroker.WIPPacts(since: day),
      publishResults: results))
  }
}
