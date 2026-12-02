public import Foundation

extension ProviderVerifier {
  /// The provider under verification and where the Pact core reaches it.
  public struct Provider: Sendable, Hashable {
    let name: String?
    let url: URL?
    let port: Int

    /// Describes the provider.
    ///
    /// - Parameters:
    ///   - name: The provider's name as written in the pacts, passed as `name` of
    ///     `pactffi_verifier_set_provider_info`. Required for a `.directories` source (the core verifies only the
    ///     pacts for this provider) and must be nil or equal to the broker's `providerName` for a broker source,
    ///     which always uses the broker's name. The core reads an empty name as `provider`, so it is rejected.
    ///   - url: The scheme (`http` or `https`), host and base path of the provider, passed as `scheme`, `host` and
    ///     `path` of `pactffi_verifier_set_provider_info`. Its port, if any, must equal `port`; a query, a fragment
    ///     and an IPv6 host are rejected. Without it the core calls `http://localhost:<port>`, the 1.x
    ///     command-line default. `localhost` may resolve to `::1` first, so pass `http://127.0.0.1` for a provider
    ///     that listens on IPv4 only.
    ///   - port: The port the provider listens on, from 1 to 65535, passed as `port` of
    ///     `pactffi_verifier_set_provider_info`.
    public init(name: String? = nil, url: URL? = nil, port: Int) {
      self.name = name
      self.url = url
      self.port = port
    }
  }
}
