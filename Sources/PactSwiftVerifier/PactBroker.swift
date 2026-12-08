public import Foundation
import PactFFI

/// A Pact Broker to fetch the pacts from, and optionally to publish the verification results to.
public struct PactBroker: Sendable, Hashable {
  /// How to authenticate with the broker.
  @nonexhaustive
  public enum Authentication: Sendable, Hashable {
    /// Basic authentication: `username` and `password` of `pactffi_verifier_broker_source_with_selectors`.
    case auth(SimpleAuth)
    /// A bearer token (Pactflow): `token` of `pactffi_verifier_broker_source_with_selectors`.
    case token(APIToken)
  }

  /// A user name and password for the broker.
  public struct SimpleAuth: Sendable, Hashable {
    let username: String
    let password: Redacted

    /// - Parameters:
    ///   - username: The user name to authenticate with.
    ///   - password: The password to authenticate with.
    public init(username: String, password: String) {
      self.username = username
      self.password = Redacted(password)
    }
  }

  /// An API token for the broker (Pactflow).
  public struct APIToken: Sendable, Hashable {
    let token: Redacted

    /// - Parameter token: The token, sent as `Authorization: Bearer <token>`.
    public init(_ token: String) {
      self.token = Redacted(token)
    }
  }

  /// Publishes the verification results to the broker: `pactffi_verifier_set_publish_options`, with
  /// ``PactBroker``'s `providerBranch` and, from the deprecated initialiser, its `providerTags`. Before it posts the
  /// results, the core puts the provider version on that branch and gives it those tags.
  ///
  /// The core publishes the result of a pact only when every interaction of that pact was verified. When a
  /// `noState`, `states` or `descriptions` filter of the options leaves out at least one interaction of a pact,
  /// nothing is published for it, neither the result nor the branch and tags, and the verification still passes. The
  /// core writes "Cannot publish verification for <consumer> as not all interactions have been verified" into the
  /// report's `output`. A `consumers` filter and a filter that selects every interaction of the pact still publish.
  public struct VerificationResults: Sendable, Hashable {
    let providerVersion: String
    let buildURL: URL?

    /// - Parameters:
    ///   - version: The provider's version (`provider_version`). It must not be empty.
    ///   - buildURL: A link to the CI build, sent with the results (`build_url`). It must be `http` or `https` with a
    ///     host, and without a user name or password, which would be published to the broker.
    public init(providerVersion version: String, buildURL: URL? = nil) {
      self.providerVersion = version
      self.buildURL = buildURL
    }
  }

  let url: URL
  let authentication: Authentication?
  let providerName: String
  let providerBranch: String?
  let providerTags: [String]
  let consumerVersionSelectors: [ConsumerVersionSelector]
  let includePending: Bool
  let includeWIP: WIPPacts?
  let verificationResults: VerificationResults?

  /// The configuration of a Pact Broker. The pacts come from `pactffi_verifier_broker_source_with_selectors`.
  ///
  /// Submit verification results only during CI builds. Pending pacts and WIP pacts are available on
  /// [Pactflow](https://pactflow.io/) by default; a self-hosted broker needs configuration for them.
  ///
  /// - Parameters:
  ///   - url: The broker's URL (`url`). It must be `http` or `https` with a host, and without a user name or
  ///     password: pass those as `auth:`.
  ///   - auth: How to authenticate (`username` and `password`, or `token`). Nil, the default, sends no
  ///     `Authorization` header, for a broker that needs none. Printing the broker or the options shows `<redacted>`
  ///     for the password and the token.
  ///     - Note: At `PACT_LOG_LEVEL=debug` or `trace` the Pact core logs the first four characters and the length of
  ///       the password or token (a secret of four characters or fewer in full). Do not use those levels in a log
  ///       that others can read.
  ///   - providerName: The provider's name at the broker. It names the provider the core asks the broker about
  ///     (`name` of `pactffi_verifier_set_provider_info`) and must not be empty.
  ///   - providerBranch: The branch of the provider version under verification. The core sends it when it fetches
  ///     the pacts (`provider_branch` of `pactffi_verifier_broker_source_with_selectors`, as `providerVersionBranch`):
  ///     the broker needs it for ``ConsumerVersionSelector/matchingBranch(consumer:)`` and uses it to work out
  ///     pending and WIP pacts. When results are published, the core puts the provider version on this branch
  ///     (`provider_branch` of `pactffi_verifier_set_publish_options`). It must not be empty or blank.
  ///   - consumerVersionSelectors: The consumer versions to verify, in the order given, one JSON object each
  ///     (`consumer_version_selectors`). Empty, the default: the broker's own default selection, which for each
  ///     consumer is the latest pact of its main branch (or, without one, of the latest version tagged with
  ///     the main branch's name, or, without that, its latest pact), and which also includes the versions
  ///     that are deployed or released and supported.
  ///   - includePending: Includes pending pacts (`enable_pending`).
  ///   - includeWIP: Includes work-in-progress pacts since a day (`include_wip_pacts_since`). The broker finds WIP
  ///     pacts only for a provider branch or provider tags, so it needs `providerBranch` (or the deprecated
  ///     initialiser's `providerTags`); without them the broker silently returns no WIP pacts, which is why the
  ///     options are rejected.
  ///     - Warning: Including WIP pacts also enables pending pacts (`enable_pending` is 1).
  ///   - verificationResults: When given, publishes the results with these details. A pact whose interactions were
  ///     not all verified, because a `filter:` left some out, gets no result (see ``VerificationResults``).
  ///     - Note: The core only logs a failed publish: a broker that refuses the results, or a pact without the
  ///       broker links the core needs (`pb:publish-verification-results`, and `pb:provider` for a branch or tags),
  ///       does not fail the verification, and the report does not show it. Check the broker to confirm. The core
  ///       retries a broker that answers 5xx for about two minutes before it gives up, so `verify` takes that long.
  public init(
    url: URL,
    auth: Authentication? = nil,
    providerName: String,
    providerBranch: String? = nil,
    consumerVersionSelectors: [ConsumerVersionSelector] = [],
    includePending: Bool = false,
    includeWIP: WIPPacts? = nil,
    publishResults verificationResults: VerificationResults? = nil
  ) {
    self.init(
      withProviderTags: [], url: url, auth: auth, providerName: providerName, providerBranch: providerBranch,
      consumerVersionSelectors: consumerVersionSelectors, includePending: includePending, includeWIP: includeWIP,
      publishResults: verificationResults)
  }

  /// Every other initialiser calls this one. It is `package` so that this package's tests can build a broker with
  /// provider tags without a deprecation warning, which the deprecated public initialiser would give under
  /// warnings as errors. It is removed in PactSwift 3.0 with `providerTags`, and its work moves into the primary
  /// initialiser.
  package init(
    withProviderTags providerTags: [String],
    url: URL,
    auth: Authentication? = nil,
    providerName: String,
    providerBranch: String? = nil,
    consumerVersionSelectors: [ConsumerVersionSelector] = [],
    includePending: Bool = false,
    includeWIP: WIPPacts? = nil,
    publishResults verificationResults: VerificationResults? = nil
  ) {
    self.url = url
    self.authentication = auth
    self.providerName = providerName
    self.providerBranch = providerBranch
    self.providerTags = providerTags
    self.consumerVersionSelectors = consumerVersionSelectors
    self.includePending = includePending
    self.includeWIP = includeWIP
    self.verificationResults = verificationResults
  }
}
