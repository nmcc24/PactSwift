import Foundation
@testable import PactFFI
import Testing

@PactCoreActor private func startPing() throws -> RunningServer {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("a ping"))
  return try handle.start(tls: false)
}

@Suite(.timeLimit(.minutes(2))) struct CoreExecutorTests {
  /// The queue is configured at default QoS, and a caller that really is at background priority does not pull it
  /// below that. The queue waits on the core's workers, which run at default QoS, during cleanup, and a higher QoS
  /// would make that wait a priority inversion. The floor is measured from inside the queue, from a caller whose
  /// priority is checked to be background (a child task that is awaited would be raised to the awaiter's priority).
  /// The caller's first job runs on the queue itself, so the measurement does not wait for a background-QoS thread.
  /// The ceiling is the configured QoS, read and not measured: dispatch can raise the queue's thread for a
  /// higher-priority caller, which this test does not check. It checks the queue, not the core's threads.
  @Test func coreQueueIsConfiguredAtDefaultQoS() async {
    let (results, sink) = AsyncStream<(caller: TaskPriority, onQueue: UInt32)>.makeStream()
    // The operation is isolated to the core's actor, so the standard library enqueues the task's first job on the
    // core's queue, with the task's background priority. No thread of the background band has to run, so a busy
    // machine, which can starve that band for minutes, cannot stall the test.
    Task.detached(priority: .background) { @PactCoreActor in
      sink.yield((Task.currentPriority, qos_class_self().rawValue))
      sink.finish()
    }
    var iterator = results.makeAsyncIterator()
    guard let result = await iterator.next() else {
      Issue.record("the background caller sent nothing")
      return
    }
    #expect(result.caller == .background, "the caller was raised before it reached the queue; the floor was not tested")
    #expect(
      result.onQueue >= QOS_CLASS_DEFAULT.rawValue,
      "a background caller pulled the core queue below default QoS; measured \(result.onQueue)"
    )
    #expect(
      PactCoreActor.queue.qos.qosClass == .default,
      "the core queue must be configured at default QoS to match the core's workers, not above it"
    )
  }

  /// The core's own threads are not ours to set: a probe on macOS found them at default QoS whichever thread builds the
  /// runtime. This pins that they never fall below it, and that the probe still finds them. It does not depend on test
  /// order: after the first core call there are always workers.
  @Test func coreWorkersNeverRunBelowDefaultQoS() async throws {
    let server = try await startPing()
    await server.shutdown()
    let classes = FFIProbe.coreWorkerQoS()
    #expect(!classes.isEmpty, "the probe found no worker thread of the core")
    #expect(classes.allSatisfy { $0 >= QOS_CLASS_DEFAULT.rawValue }, "worker QoS classes: \(classes)")
  }

  /// A server dropped without `shutdown()` is cleaned up on the core's executor. The test waits for the cleanup's
  /// own report, so it assumes nothing about when the fallback runs.
  @Test(.timeLimit(.minutes(1)))
  func deinitFallbackFreesServerAndHandle() async throws {
    let server = try await startPing()
    let watch = await CleanupWatch.watch(port: server.port)
    // Using the server after the awaits keeps it alive until the watch is registered.
    _ = consume server
    let report = await watch.next()
    #expect(
      report?.path == .fallback,
      "the dropped server was not cleaned up by the fallback: \(String(describing: report))"
    )
    #expect(report?.stillRegistered == false, "the core still knew the mock server after its cleanup")
    #expect(report?.handleFreed == true, "the core still knew the pact handle after its cleanup")
  }

  /// `shutdown()` returns only after its cleanup ran on the core's queue.
  @PactCoreActor @Test func shutdownWaitsForTheCore() async throws {
    let server = try startPing()
    let watch = CleanupWatch.watch(port: server.port)
    await server.shutdown()
    #expect(watch.report?.path == .shutdown, "shutdown() returned before its cleanup ran")
  }
}
