/// The version written into every pact file as `metadata.pactSwift.version`, and the one the verifier reports to the
/// core. Both products report it.
package enum PactSwiftVersion {
  /// `Scripts/release` sets this line; keep it on one line.
  package static let current = "2.0.0-beta.2-dev"
}
