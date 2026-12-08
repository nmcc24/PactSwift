import Foundation
import PactSwiftVerifier

// Compile-only: never called. These are the switches a provider's tests write over PactSwiftVerifier's public enums,
// as PublicEnumSwitches.swift does for PactSwift's. Each enum is @nonexhaustive (SE-0487), so in another package
// each switch needs `@unknown default`. A PR that adds a case adds it here and to Tests/ClientPackage/CompileFailures:
// CI builds this package with warnings as errors, so a missing known case fails the build.

func describe(_ error: ProviderVerifier.VerificationError) -> String {
  switch error {
  case .invalidOptions(let failure): "invalidOptions: \(failure.reason)"
  case .verificationFailed(let report): "verificationFailed: \(report.interactions.count) interactions"
  case .coreFailure(let failure): "coreFailure \(failure.code.map { "\($0)" } ?? "none"): \(failure.message)"
  @unknown default: "a VerificationError this client does not know"
  }
}

/// A provider's test that catches the typed error and switches over it.
func outcome(of options: ProviderVerifier.Options) async -> String {
  do {
    let report = try await ProviderVerifier().verify(options: options)
    return "verified \(report.interactions.count) interactions"
  } catch let error as ProviderVerifier.VerificationError {
    return describe(error)
  } catch is CancellationError {
    return "cancelled"
  } catch {
    return "another error: \(error)"
  }
}

func describe(_ source: ProviderVerifier.Options.PactsSource) -> String {
  switch source {
  case .broker: "a Pact Broker"
  // `isFileURL` exists only on `URL`, so these pin the payload type from another package.
  case .directories(let directories): "\(directories.filter(\.isFileURL).count) directories"
  case .files(let files): "\(files.filter(\.isFileURL).count) files"
  case .urls(let urls): "\(urls.count) URLs"
  @unknown default: "a pacts source this client does not know"
  }
}

func describe(_ filter: ProviderVerifier.Options.FilterPacts) -> String {
  switch filter {
  case .noState: "interactions without a provider state"
  case .states(let values): "\(values.count) provider states"
  case .descriptions(let values): "\(values.count) descriptions"
  case .consumers(let values): "\(values.count) consumers"
  @unknown default: "a filter this client does not know"
  }
}

func describe(_ authentication: PactBroker.Authentication) -> String {
  switch authentication {
  case .auth: "basic authentication"
  case .token: "a bearer token"
  @unknown default: "an authentication this client does not know"
  }
}
