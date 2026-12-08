import Foundation
import PactSwift

// Compile-only: never called. These are the switches a client writes over PactSwift's public enums. The enums that
// may gain cases in 2.x are @nonexhaustive (SE-0487), so in another package each switch needs `@unknown default`.
// A PR that adds a case adds it here and to Tests/ClientPackage/CompileFailures: CI builds this package with
// warnings as errors, so a missing known case fails the build.

func describe(_ error: PactError) -> String {
  switch error {
  case .invalidPact(let failure): "invalidPact: \(failure.reason)"
  case .invalidInteraction(let failure): "invalidInteraction \(failure.interactionDescription): \(failure.reason)"
  case .serverStartFailed(let failure): "serverStartFailed \(failure.code): \(failure.message)"
  case .verificationFailed(let failure):
    "verificationFailed: \(failure.mismatches.count) mismatches, body error \(failure.bodyError.map { "\($0)" } ?? "none")"
  case .pactFileWriteFailed(let failure):
    "pactFileWriteFailed \(failure.path) \(String(describing: failure.code)): \(failure.message)"
  case .coreFailure(let failure): "coreFailure: \(failure.message)"
  @unknown default: "a PactError this client does not know"
  }
}

/// A client that catches the error by type and switches over it.
func outcome(of pact: Pact, _ interaction: Interaction) async -> String {
  do {
    try await pact.run(interaction) { _ in }
    return "passed"
  } catch let error as PactError {
    return describe(error)
  } catch {
    return "the body threw \(error)"
  }
}

/// A client that reads the reason that the Pact core logged for a failure to start.
func reasonOfAStartFailure(_ failure: PactError.StartFailure) -> String? { failure.coreReason }

/// A client that reads the code of a failure to start, as the README shows.
func codeOfAPortFailure(_ run: () async throws -> Void) async -> Int32? {
  do {
    try await run()
    return nil
  } catch PactError.serverStartFailed(let failure) where failure.code == -3 {
    return failure.code
  } catch {
    return nil
  }
}

func describe(_ kind: PactError.Mismatch.Kind) -> String {
  switch kind {
  case .missingRequest: "missing request"
  case .requestNotFound: "request not found"
  case .requestMismatch: "request mismatch"
  case .unknown(let text): "unknown kind \(text)"
  @unknown default: "a kind this client does not know"
  }
}

func describe(_ transport: Pact.Transport) -> String {
  switch transport {
  case .http: "http"
  case .https: "https"
  @unknown default: "a transport this client does not know"
  }
}

func describe(_ method: Interaction.Method) -> String {
  switch method {
  case .get: "get"
  case .head: "head"
  case .post: "post"
  case .put: "put"
  case .patch: "patch"
  case .delete: "delete"
  case .trace: "trace"
  case .connect: "connect"
  case .options: "options"
  @unknown default: "a method this client does not know"
  }
}

func describe(_ format: PactValue.UUIDFormat) -> String {
  switch format {
  case .simple: "simple"
  case .lowercaseHyphenated: "lowercase hyphenated"
  case .uppercaseHyphenated: "uppercase hyphenated"
  case .urn: "urn"
  @unknown default: "a format this client does not know"
  }
}

func describe(_ verification: PactValue.GeneratorVerification) -> String {
  switch verification {
  case .byType: "by type"
  case .exactExample: "exact example"
  @unknown default: "a verification this client does not know"
  }
}

/// `PactValue.Combine` is closed on purpose, so its switch needs no `@unknown default`.
func describe(_ combine: PactValue.Combine) -> String {
  switch combine {
  case .and: "all"
  case .or: "any"
  }
}
