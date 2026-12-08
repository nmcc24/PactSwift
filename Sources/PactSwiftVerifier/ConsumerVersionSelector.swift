extension PactBroker {
  /// Selects the consumer versions whose pacts a provider verifies from a Pact Broker.
  ///
  /// Make a selector with one of the static functions. The Pact documentation recommends
  /// `[.mainBranch(), .matchingBranch(), .deployedOrReleased()]` for most providers; see
  /// [https://docs.pact.io/selectors](https://docs.pact.io/selectors). Every function takes `consumer`, which limits the
  /// selector to the pacts of that consumer.
  ///
  /// The selectors need the consumers' data in the broker: branch selectors find only pacts published with a branch,
  /// and environment selectors only versions whose deployments or releases are recorded. There is no selector by tag.
  ///
  /// Each selector is sent to the Pact core as one JSON object in `consumer_version_selectors` of
  /// `pactffi_verifier_broker_source_with_selectors`, and the core sends it on to the broker. That JSON is not part of
  /// the API, so a 2.x release can add selectors without breaking a caller.
  ///
  /// A selector's values are checked when ``ProviderVerifier/verify(options:)`` runs, with the other options: an empty
  /// or blank name throws ``ProviderVerifier/VerificationError/invalidOptions(_:)`` before anything is sent.
  public struct ConsumerVersionSelector: Sendable, Hashable {
    private enum Kind: Sendable, Hashable {
      case mainBranch
      case branch(String)
      case matchingBranch
      case deployedOrReleased
      case deployed(environment: String)
      case released(environment: String)
    }

    private let kind: Kind
    private let consumer: String?

    private init(_ kind: Kind, consumer: String?) {
      self.kind = kind
      self.consumer = consumer
    }

    /// The latest pact of each consumer's main branch (`{"mainBranch": true}`). The consumer must publish its pacts
    /// with a branch and have its main branch set in the broker.
    ///
    /// - Parameter consumer: Selects the pacts of this consumer only. It must not be empty or blank.
    public static func mainBranch(consumer: String? = nil) -> Self {
      Self(.mainBranch, consumer: consumer)
    }

    /// The latest pact of each consumer's branch `name` (`{"branch": name}`). The consumer must publish its pacts with
    /// a branch.
    ///
    /// - Parameters:
    ///   - name: The consumer's branch. It must not be empty or blank.
    ///   - consumer: Selects the pacts of this consumer only. It must not be empty or blank.
    ///
    /// There is no fallback branch: Pact Broker versions before 2.123.0 accept `fallbackBranch` and ignore it, so a
    /// fallback would silently do nothing there. To verify a consumer's feature branch and its main branch, pass
    /// `[.branch(name), .mainBranch()]`, or ``matchingBranch(consumer:)`` and ``mainBranch(consumer:)`` when the
    /// provider is on a branch of the same name. A fallback may be added in a later 2.x release.
    public static func branch(_ name: String, consumer: String? = nil) -> Self {
      Self(.branch(name), consumer: consumer)
    }

    /// The latest pact of each consumer branch that has the same name as the provider's branch
    /// (`{"matchingBranch": true}`), so that a consumer and a provider feature branch of the same name are verified
    /// together.
    ///
    /// It needs ``PactBroker``'s `providerBranch`, which the core sends to the broker when it fetches the pacts.
    /// Without it the options are invalid.
    ///
    /// - Parameter consumer: Selects the pacts of this consumer only. It must not be empty or blank.
    public static func matchingBranch(consumer: String? = nil) -> Self {
      Self(.matchingBranch, consumer: consumer)
    }

    /// The pacts of every consumer version that is currently deployed, or released and supported, in any environment
    /// (`{"deployedOrReleased": true}`). The consumer's deployments and releases must be recorded in the broker.
    ///
    /// - Parameter consumer: Selects the pacts of this consumer only. It must not be empty or blank.
    public static func deployedOrReleased(consumer: String? = nil) -> Self {
      Self(.deployedOrReleased, consumer: consumer)
    }

    /// The pacts of every consumer version that is currently deployed to `environment`
    /// (`{"deployed": true, "environment": environment}`). The consumer's deployments must be recorded in the broker.
    ///
    /// - Parameters:
    ///   - environment: The environment's name in the broker. It must not be empty or blank. A name the broker does
    ///     not know makes the broker refuse the request, and the report lists a failed pact source.
    ///   - consumer: Selects the pacts of this consumer only. It must not be empty or blank.
    public static func deployed(to environment: String, consumer: String? = nil) -> Self {
      Self(.deployed(environment: environment), consumer: consumer)
    }

    /// The pacts of every consumer version that is released and supported in `environment`
    /// (`{"released": true, "environment": environment}`). The consumer's releases must be recorded in the broker.
    ///
    /// - Parameters:
    ///   - environment: The environment's name in the broker. It must not be empty or blank. A name the broker does
    ///     not know makes the broker refuse the request, and the report lists a failed pact source.
    ///   - consumer: Selects the pacts of this consumer only. It must not be empty or blank.
    public static func released(in environment: String, consumer: String? = nil) -> Self {
      Self(.released(environment: environment), consumer: consumer)
    }
  }
}

extension PactBroker.ConsumerVersionSelector {
  /// The selector under the broker's key names, for `JSONEncoder`; nil fields are left out. A separate type, because
  /// a conformance of the public type to `Encodable` would be public. The field types must stay those of the core's
  /// `ConsumerVersionSelector` (pact_verifier pact_broker.rs): the core silently drops a selector with a field of
  /// another type.
  struct Wire: Encodable {
    var mainBranch: Bool?
    var branch: String?
    var matchingBranch: Bool?
    var deployedOrReleased: Bool?
    var deployed: Bool?
    var released: Bool?
    var environment: String?
    var consumer: String?
  }

  var wire: Wire {
    var wire = Wire(consumer: consumer)
    switch kind {
    case .mainBranch:
      wire.mainBranch = true
    case .branch(let name):
      wire.branch = name
    case .matchingBranch:
      wire.matchingBranch = true
    case .deployedOrReleased:
      wire.deployedOrReleased = true
    case .deployed(let environment):
      wire.deployed = true
      wire.environment = environment
    case .released(let environment):
      wire.released = true
      wire.environment = environment
    }
    return wire
  }

  /// True for `matchingBranch`, which the broker answers only with a provider branch.
  var needsProviderBranch: Bool {
    if case .matchingBranch = kind { true } else { false }
  }

  /// Why the broker cannot take this selector, or nil. The kind's own names first, then `consumer`.
  var problem: String? {
    switch kind {
    case .branch(let name):
      if Self.isBlank(name) { return "the branch name is empty or blank" }
    case .deployed(let environment), .released(let environment):
      if Self.isBlank(environment) { return "the environment name is empty or blank" }
    case .mainBranch, .matchingBranch, .deployedOrReleased:
      break
    }
    if let consumer, Self.isBlank(consumer) { return "the consumer name is empty or blank" }
    return nil
  }

  /// The broker refuses a name of only whitespace, as it does an empty one.
  private static func isBlank(_ value: String) -> Bool {
    value.allSatisfy(\.isWhitespace)
  }
}
