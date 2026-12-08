import Foundation
import PactSwiftVerifier
import Testing

extension StubServer {
  /// Options that verify `source` against this server as the provider (`http://127.0.0.1:<port>`).
  func options(
    _ source: ProviderVerifier.Options.PactsSource,
    providerName: String? = Pacts.providerName,
    filter: ProviderVerifier.Options.FilterPacts? = nil,
    stateChangeURL: URL? = nil,
    requestTimeout: Duration = .seconds(5)
  ) -> ProviderVerifier.Options {
    ProviderVerifier.Options(
      provider: .init(name: providerName, url: baseURL, port: Int(port)),
      pactsSource: source,
      filter: filter,
      stateChangeURL: stateChangeURL,
      requestTimeout: requestTimeout)
  }

  /// `METHOD /path` of every request the server has seen, in order.
  func requestLines() async -> [String] {
    await log.requests.map { "\($0.method) \($0.path)" }
  }
}

/// What `verify` throws, or nil when it returns.
func failure(of options: ProviderVerifier.Options) async -> ProviderVerifier.VerificationError? {
  do {
    _ = try await ProviderVerifier().verify(options: options)
    return nil
  } catch let error as ProviderVerifier.VerificationError {
    return error
  } catch {
    Issue.record("unexpected error \(error)")
    return nil
  }
}

extension ProviderVerifier.VerificationError {
  /// The report of a `verificationFailed` error.
  var failedReport: VerificationReport? {
    guard case .verificationFailed(let report) = self else { return nil }
    return report
  }

  var firstLine: String {
    description.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
  }
}
