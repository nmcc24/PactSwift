import Foundation
import PactSwift

// Compile-only: never called. These are the switches a client writes over PactSwift's public enums. The enums that
// may gain cases in 2.x are @nonexhaustive (SE-0487), so in another package each switch needs `@unknown default`.
// A PR that adds a case adds it here and to Tests/ClientPackage/CompileFailures: CI builds this package with
// warnings as errors, so a missing known case fails the build.

func describe(_ error: PactError) -> String {
  switch error {
  case .invalidPact(let reason): "invalidPact: \(reason)"
  case .invalidInteraction(let description, let reason): "invalidInteraction \(description): \(reason)"
  case .serverStartFailed(let code, let message): "serverStartFailed \(code): \(message)"
  case .verificationFailed(let mismatches, let bodyError):
    "verificationFailed: \(mismatches.count) mismatches, body error \(bodyError.map { "\($0)" } ?? "none")"
  case .pactFileWriteFailed(let path, let code, let message):
    "pactFileWriteFailed \(path) \(String(describing: code)): \(message)"
  case .coreFailure(let message): "coreFailure: \(message)"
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

func describe(_ kind: Mismatch.Kind) -> String {
  switch kind {
  case .missingRequest: "missing request"
  case .requestNotFound: "request not found"
  case .requestMismatch: "request mismatch"
  case .unknown(let text): "unknown kind \(text)"
  @unknown default: "a kind this client does not know"
  }
}

func describe(_ transport: Transport) -> String {
  switch transport {
  case .http: "http"
  case .https: "https"
  @unknown default: "a transport this client does not know"
  }
}

func describe(_ method: HTTPMethod) -> String {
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

func describe(_ format: UUIDFormat) -> String {
  switch format {
  case .simple: "simple"
  case .lowercaseHyphenated: "lowercase hyphenated"
  case .uppercaseHyphenated: "uppercase hyphenated"
  case .urn: "urn"
  @unknown default: "a format this client does not know"
  }
}

func describe(_ verification: GeneratorVerification) -> String {
  switch verification {
  case .byType: "by type"
  case .exactExample: "exact example"
  @unknown default: "a verification this client does not know"
  }
}

/// `Matcher.Combine` is closed on purpose, so its switch needs no `@unknown default`.
func describe(_ combine: Matcher.Combine) -> String {  // PactValue.Combine after commit 4
  switch combine {
  case .and: "all"
  case .or: "any"
  }
}
