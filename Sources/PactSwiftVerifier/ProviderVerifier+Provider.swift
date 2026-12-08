public import Foundation

extension ProviderVerifier {
  /// The provider under verification and where the Pact core reaches it.
  public struct Provider: Sendable, Hashable {
    let name: String?
    let url: URL?
    let port: UInt16?

    /// Describes a provider that is reached at a URL.
    ///
    /// The port is the URL's port. Without one in the URL, it is `port`, and without that it is 80 for `http` and
    /// 443 for `https`. Pass `port` only for a URL that has none: a URL and a `port` that differ throw
    /// ``ProviderVerifier/VerificationError/invalidOptions(reason:)``.
    ///
    /// - Parameters:
    ///   - name: The provider's name as written in the pacts, passed as `name` of
    ///     `pactffi_verifier_set_provider_info`. Required for a `.directories` source (the core verifies only the
    ///     pacts for this provider) and must be nil or equal to the broker's `providerName` for a broker source,
    ///     which always uses the broker's name. The core reads an empty name as `provider`, so it is rejected.
    ///   - url: The scheme (`http` or `https`), host, port and base path of the provider, passed as `scheme`, `host`,
    ///     `port` and `path` of `pactffi_verifier_set_provider_info`. A query, a fragment and an IPv6 host are
    ///     rejected, as is a port outside 1 to 65535. `localhost` may resolve to `::1` first, so pass
    ///     `http://127.0.0.1:<port>` for a provider that listens on IPv4 only.
    ///   - port: The port of a URL that has none, from 1 to 65535. Nil by default.
    public init(name: String? = nil, url: URL, port: UInt16? = nil) {
      self.name = name
      self.url = url
      self.port = port
    }

    /// Describes a provider that is reached by its port only.
    ///
    /// Without a URL the core calls `http://localhost:<port>`, the 1.x command-line default. `localhost` may resolve
    /// to `::1` first, so pass a URL such as `http://127.0.0.1:<port>` for a provider that listens on IPv4 only.
    ///
    /// - Parameters:
    ///   - name: The provider's name as written in the pacts. See ``init(name:url:port:)``.
    ///   - port: The port the provider listens on, from 1 to 65535, passed as `port` of
    ///     `pactffi_verifier_set_provider_info`.
    public init(name: String? = nil, port: UInt16) {
      self.name = name
      self.url = nil
      self.port = port
    }
  }
}
