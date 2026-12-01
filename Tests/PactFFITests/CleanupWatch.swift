@testable import PactFFI

/// Waits for the cleanup report of one mock server. Create it while the server is alive: the port is that server's
/// until its cleanup, and cleanups run one at a time on the core's queue, so the first report for the port is this
/// server's, even if another server gets the port afterwards.
@PactCoreActor
final class CleanupWatch {
  private static var pending: [UInt16: CleanupWatch] = [:]
  private static var installed = false

  /// The report, once the cleanup ran.
  private(set) var report: CleanupReport?
  private let reports: AsyncStream<CleanupReport>
  private let continuation: AsyncStream<CleanupReport>.Continuation

  static func watch(port: UInt16) -> CleanupWatch {
    if !installed {
      installed = true
      RunningServer.cleanupObservers.append { report in
        CleanupWatch.pending.removeValue(forKey: report.port)?.deliver(report)
      }
    }
    let watch = CleanupWatch()
    pending[port] = watch
    return watch
  }

  private init() {
    let pair = AsyncStream<CleanupReport>.makeStream()
    reports = pair.stream
    continuation = pair.continuation
  }

  private func deliver(_ report: CleanupReport) {
    self.report = report
    continuation.yield(report)
    continuation.finish()
  }

  /// Waits for the report: for the fallback in `deinit`, which runs some time after the drop.
  func next() async -> CleanupReport? {
    for await report in reports { return report }
    return nil
  }
}
