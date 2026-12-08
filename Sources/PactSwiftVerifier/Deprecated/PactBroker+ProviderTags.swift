public import Foundation

extension PactBroker {
  /// The configuration of a Pact Broker with provider tags. It takes the arguments of
  /// ``init(url:auth:providerName:providerBranch:consumerVersionSelectors:includePending:includeWIP:publishResults:)``,
  /// which describes them, and `providerTags`.
  ///
  /// This form is deprecated and will be removed in PactSwift 3.0. It stays in every 2.x release. Branches and
  /// environments have replaced tags in the Pact Broker: use `providerBranch`, record deployments, and check with
  /// `can-i-deploy --to-environment`.
  ///
  /// - Parameter providerTags: Tags of the provider version under verification, sent in the same two places as
  ///   `providerBranch` (`provider_tags`, as `providerVersionTags` when fetching; given to the provider version when
  ///   publishing). None may be empty. They also satisfy the rule that WIP pacts need a provider branch or tags.
  @available(
    *, deprecated,
    message:
      "Provider tags are replaced by branches and environments; use providerBranch: and record deployments (can-i-deploy --to-environment). This form will be removed in PactSwift 3.0."
  )
  public init(
    url: URL,
    auth: Authentication? = nil,
    providerName: String,
    providerBranch: String? = nil,
    providerTags: [String],
    consumerVersionSelectors: [ConsumerVersionSelector] = [],
    includePending: Bool = false,
    includeWIP: WIPPacts? = nil,
    publishResults verificationResults: VerificationResults? = nil
  ) {
    self.init(
      withProviderTags: providerTags, url: url, auth: auth, providerName: providerName,
      providerBranch: providerBranch, consumerVersionSelectors: consumerVersionSelectors,
      includePending: includePending, includeWIP: includeWIP, publishResults: verificationResults)
  }
}
