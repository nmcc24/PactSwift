/// The version written into every pact file as `metadata.pactSwift.version`, and the one the verifier reports to the
/// core. Both products report it.
package enum PactSwiftVersion {
  /// PR 11's release script owns this line.
  package static let current = "2.0.0-dev"
}
