// PactSwift 2.0: values, interactions and the scoped run; the verifier arrives in PR 9.
// They sit on top of the internal PactFFI target that wraps the Pact core.

/// The version written into every pact file as `metadata.pactSwift.version`.
package enum PactSwiftVersion {
  /// PR 11's release script owns this line.
  package static let current = "2.0.0-dev"
}
