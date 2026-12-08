public import Foundation

extension PactBroker {
  /// Work-in-progress pacts: pacts that do not match the consumer version selectors yet, verified without failing the
  /// whole run.
  public struct WIPPacts: Sendable, Hashable {
    let sinceDate: Date

    /// - Parameter date: The first day of WIP pacts, sent as a calendar day (`yyyy-MM-dd`) in the current time zone:
    ///   `include_wip_pacts_since` of `pactffi_verifier_broker_source_with_selectors`.
    public init(since date: Date) {
      self.sinceDate = date
    }
  }
}
