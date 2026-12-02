/// Selects which consumer versions' pacts the provider verifies, as a Pact Broker consumer version selector.
///
/// See [https://docs.pact.io/selectors](https://docs.pact.io/selectors) for more context. Each selector is sent to
/// the core as one JSON object in `consumer_version_selectors` of `pactffi_verifier_broker_source_with_selectors`,
/// without its nil fields.
public struct VersionSelector: Codable, Sendable, Hashable {
  let tag: String
  let fallbackTag: String?
  let latest: Bool
  let consumer: String?

  /// - Parameters:
  ///   - tag: The version tag of the consumer to verify.
  ///   - fallbackTag: The tag to use if `tag` does not exist.
  ///   - latest: Whether to verify only the pact of the latest application version with that tag.
  ///   - consumer: Selects the pacts of this consumer only.
  public init(tag: String, fallbackTag: String? = nil, latest: Bool = true, consumer: String? = nil) {
    self.tag = tag
    self.fallbackTag = fallbackTag
    self.latest = latest
    self.consumer = consumer
  }
}
