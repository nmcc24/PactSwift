public import Foundation

extension ProviderVerifier {
  /// What to verify and how to reach the provider.
  ///
  /// Options are validated before the Pact core runs: an invalid option throws
  /// ``VerificationError/invalidOptions(_:)`` and nothing is sent to the provider. The rejections are: a port
  /// outside 1 to 65535, in ``Provider`` or in its URL; a provider URL that is not `http` or `https`, has no host, has
  /// an IPv6 host, has a query or fragment, or has a port that differs from ``Provider/init(name:url:port:)``'s
  /// `port`; a provider, broker, state change, `.urls` or build URL that is not `http` or `https`, has no host, or has
  /// a user name or password (for a broker, pass them as `PactBroker(auth:)`); a
  /// `.directories` source without ``Provider/init(name:url:port:)``'s `name`; a
  /// `.directories` or `.files` URL that is not a file URL, is relative to a base URL, has a host other than
  /// `localhost`, has user information or a port, has a query or fragment, has an encoded `/` or NUL in its path, or
  /// has a path that is not absolute; a broker source whose provider name differs from ``Provider``'s or is empty; an
  /// empty source or filter value; an empty provider name, provider tag or provider version to publish; an empty or
  /// blank provider branch, or name in a consumer version selector;
  /// ``PactBroker/ConsumerVersionSelector/matchingBranch(consumer:)`` without a provider branch; WIP pacts without a
  /// provider branch or provider tags; a request timeout under one millisecond; and, unless `allowPlugins` is true, a `.files` or
  /// `.directories` pact that declares a Pact plugin (checked when ``ProviderVerifier/verify(options:)`` starts). No
  /// `invalidOptions` message prints a URL or any part of one. The Pact core's own output, which `verificationFailed`
  /// and `coreFailure` include, can name the broker and pact URLs, so do not put a secret in the path or query of a
  /// URL.
  public struct Options: Sendable, Hashable {
    /// Where the pacts come from.
    @nonexhaustive
    public enum PactsSource: Sendable, Hashable {
      /// A Pact Broker: `pactffi_verifier_broker_source_with_selectors`, used for every broker source. The core
      /// asks the broker for the pacts to verify, with the selectors of the broker when given.
      case broker(PactBroker)
      /// Directories of pact files: `pactffi_verifier_add_directory_source`, one call per directory, with the URL's
      /// path. Each must be an absolute file URL; build it from `#filePath` or another absolute URL, for example
      /// `URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Pacts", directoryHint: .isDirectory)`.
      /// The core verifies only the pacts whose provider is ``Provider/init(name:url:port:)``'s `name`.
      case directories([URL])
      /// Pact files: `pactffi_verifier_add_file_source`, one call per file, with the URL's path. Each must be an
      /// absolute file URL, as for ``directories(_:)``.
      case files([URL])
      /// Pacts served over HTTP: `pactffi_verifier_url_source`, one call per URL, without authentication. A URL must be
      /// `http` or `https` with a host, without a user name or password. To fetch pacts with credentials, use a
      /// `.broker` source with `PactBroker(auth:)`.
      case urls([URL])
    }

    /// Limits the interactions that are verified. An empty array of values means no filter. Every value must be
    /// non-empty.
    ///
    /// A pact whose interactions were not all verified gets no published result: when a ``PactBroker`` publishes its
    /// results, a `noState`, `states` or `descriptions` filter that leaves out at least one interaction of a pact
    /// stops the core publishing for that pact, and the core writes a warning into the report's `output`.
    /// `consumers` and a filter that selects every interaction of the pact still publish.
    @nonexhaustive
    public enum FilterPacts: Sendable, Hashable {
      /// Verifies only interactions without a provider state: `pactffi_verifier_set_filter_info` with
      /// `filter_no_state`.
      case noState
      /// Verifies only interactions with a matching provider state: `filter_state` of
      /// `pactffi_verifier_set_filter_info`. Each value is a regular expression that matches anywhere in the state.
      /// Several values are joined into one alternation, so an interaction is verified when any of them matches.
      case states([String])
      /// Verifies only interactions with a matching description: `filter_description` of
      /// `pactffi_verifier_set_filter_info`. Each value is a regular expression that matches anywhere in the
      /// description. Several values are joined into one alternation, so an interaction is verified when any of
      /// them matches.
      case descriptions([String])
      /// Verifies only the pacts of these consumers: `pactffi_verifier_set_consumer_filters`. A directory source
      /// still needs the provider's name.
      case consumers([String])
    }

    let provider: Provider
    let pactsSource: PactsSource
    let filter: FilterPacts?
    let stateChangeURL: URL?
    let requestTimeout: Duration
    let allowPlugins: Bool

    /// Describes one verification.
    ///
    /// - Parameters:
    ///   - provider: The provider under verification.
    ///   - pactsSource: Where the pacts come from.
    ///   - filter: Limits the interactions that are verified.
    ///   - stateChangeURL: The URL the core posts provider state changes to, as JSON in the body, before each
    ///     interaction and without a teardown request: `pactffi_verifier_set_provider_state` with `url`, `teardown`
    ///     0 and `body` 1. The core retries a request that fails with a 5xx, 408 or 429 response up to 8 times with
    ///     back-off (`PACT_PROVIDER_STATE_CHANGE_RETRIES` changes that). It must be `http` or `https` with a host,
    ///     and without a user name or password.
    ///   - requestTimeout: How long each request to the provider may take, from 1 millisecond: `request_timeout` of
    ///     `pactffi_verifier_set_verification_options`, in milliseconds. It also bounds the state change requests.
    ///     The core has no timeout for the verification as a whole.
    ///   - allowPlugins: Allows pacts from a `.files` or `.directories` source that declare a Pact plugin (a `plugins`
    ///     list in their metadata). When the Pact core verifies such a pact and the plugin is not installed in
    ///     `~/.pact/plugins` (or `$PACT_PLUGIN_DIR`, when set), the core downloads it from the Pact Foundation's plugin
    ///     index and runs it as a child process. With `false`, the default, a `.files` or `.directories` source that
    ///     holds such a pact throws ``VerificationError/invalidOptions(_:)`` before anything runs. Every pact of
    ///     the source is checked, also one that a `.consumers` filter leaves out.
    ///
    ///     - Important: Only local files are checked. For `.broker` and `.urls` sources the core downloads the pacts
    ///       during the run, and it downloads and runs any plugin that a pact declares, whatever this value is. To have
    ///       such pacts checked, download them and pass them as `.files`. See SECURITY.md. Once the core can refuse
    ///       plugins, a 2.x minor release may make `false` apply to `.broker` and `.urls` sources too.
    public init(
      provider: Provider,
      pactsSource: PactsSource,
      filter: FilterPacts? = nil,
      stateChangeURL: URL? = nil,
      requestTimeout: Duration = .seconds(5),
      allowPlugins: Bool = false
    ) {
      self.provider = provider
      self.pactsSource = pactsSource
      self.filter = filter
      self.stateChangeURL = stateChangeURL
      self.requestTimeout = requestTimeout
      self.allowPlugins = allowPlugins
    }
  }
}
