/// One call of the Pact core's verifier API, with exactly the arguments it is made with. A `VerifierPlan`
/// is an ordered list of them; `VerifierExecutor` makes each call, in order, and no other configuration call.
package enum VerifierCall: Sendable, Hashable {
  /// `pactffi_verifier_set_provider_info`. A nil string is passed as NULL, which the core reads as its default
  /// (name "provider", scheme "http", host "localhost", path "/").
  case setProviderInfo(name: String?, scheme: String?, host: String?, port: UInt16, path: String?)
  /// `pactffi_verifier_add_file_source`.
  case addFileSource(String)
  /// `pactffi_verifier_add_directory_source`.
  case addDirectorySource(String)
  /// `pactffi_verifier_url_source`.
  case urlSource(url: String, username: String?, password: Redacted?, token: Redacted?)
  /// `pactffi_verifier_broker_source_with_selectors`. Each selector is one JSON object as text.
  case brokerSourceWithSelectors(
    url: String, username: String?, password: Redacted?, token: Redacted?,
    enablePending: Bool, includeWIPPactsSince: String?,
    providerTags: [String], providerBranch: String?,
    consumerVersionSelectors: [String], consumerVersionTags: [String])
  /// `pactffi_verifier_set_filter_info`.
  case setFilterInfo(description: String?, state: String?, noState: Bool)
  /// `pactffi_verifier_set_consumer_filters`.
  case setConsumerFilters([String])
  /// `pactffi_verifier_set_provider_state`.
  case setProviderState(url: String, teardown: Bool, body: Bool)
  /// `pactffi_verifier_set_verification_options`.
  case setVerificationOptions(disableSSLVerification: Bool, requestTimeoutMilliseconds: UInt64)
  /// `pactffi_verifier_set_publish_options`.
  case setPublishOptions(providerVersion: String, buildURL: String?, providerTags: [String], providerBranch: String?)
  /// `pactffi_verifier_set_coloured_output`.
  case setColouredOutput(Bool)
}

/// The calls of one verification, in the order they are made. Order matters: `setProviderInfo` must come
/// before every source, because the core copies the provider name into a broker source when that source is
/// added. A broker source added first would ask the broker for the pacts of a provider named "provider".
package struct VerifierPlan: Sendable, Hashable {
  package var calls: [VerifierCall]
  package init(calls: [VerifierCall]) { self.calls = calls }
}

/// What `pactffi_verifier_execute` returned, with the verifier's text output (ANSI codes stripped) and its JSON
/// report. Either string is nil when the core returned NULL. `coreMessage` is the core's last error on the
/// verifying thread after the run, which the core sets when it catches a panic; nil when there is none.
package struct VerifierOutcome: Sendable, Hashable {
  package let code: Int32
  package let output: String?
  package let json: String?
  package let coreMessage: String?

  package init(code: Int32, output: String?, json: String?, coreMessage: String? = nil) {
    self.code = code
    self.output = output
    self.json = json
    self.coreMessage = coreMessage
  }
}
