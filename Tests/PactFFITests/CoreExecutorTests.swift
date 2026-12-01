import Foundation
@testable import PactFFI
import Testing

@PactCoreActor private func queueQoS() -> UInt32 { qos_class_self().rawValue }

@PactCoreActor private func startPing() throws -> RunningServer {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("a ping"))
  return try handle.start(tls: false)
}

@Suite struct CoreExecutorTests {
  /// A low-priority caller still reaches the core queue at default QoS or above, and the queue is configured at
  /// default QoS. The queue waits on the core's workers, which run at default QoS, during cleanup, and a higher QoS
  /// would make that wait a priority inversion. The floor is measured from inside the queue. The ceiling is read from
  /// the queue's configuration, because a measurement can be raised by an override from a higher-priority job. This
  /// checks the queue, not the core's threads.
  @Test func coreQueueRunsAtDefaultQoS() async {
    let raw = await Task(priority: .background) { await queueQoS() }.value
    #expect(
      raw >= QOS_CLASS_DEFAULT.rawValue,
      "a background caller must not pull the core queue below default QoS; measured \(raw)"
    )
    #expect(
      PactCoreActor.queue.qos.qosClass == .default,
      "the core queue must be configured at default QoS to match the core's workers, not above it"
    )
  }

  /// The core's own threads are not ours to set: the spike found them at default QoS whichever thread builds the
  /// runtime. This pins that they never fall below it, and that the probe still finds them. It does not depend on test
  /// order: after the first core call there are always workers.
  @Test func coreWorkersNeverRunBelowDefaultQoS() async throws {
    let server = try await startPing()
    await server.shutdown()
    let classes = FFIProbe.coreWorkerQoS()
    #expect(!classes.isEmpty, "the probe found no worker thread of the core")
    #expect(classes.allSatisfy { $0 >= QOS_CLASS_DEFAULT.rawValue }, "worker QoS classes: \(classes)")
  }

  /// A server dropped without `shutdown()` is cleaned up on the core's executor, ahead of any later job.
  @Test func deinitFallbackFreesServerAndHandle() async throws {
    let server = try await startPing()
    let port = server.port
    let pact = server.pact
    let before = await RunningServer.fallbackCleanupCount(port: port)
    _ = consume server
    let after = await RunningServer.fallbackCleanupCount(port: port)
    let registered = await RunningServer.isRegistered(port: port)
    let handleExists = await FFIProbe.handleExists(pact)
    #expect(after == before + 1)
    #expect(!registered)
    #expect(!handleExists)
  }

  /// `shutdown()` returns only after its job ran, which was queued behind the marker.
  @Test func shutdownWaitsForTheCore() async throws {
    let server = try await startPing()
    let (marks, mark) = AsyncStream<Void>.makeStream()
    PactCoreActor.queue.async {
      Thread.sleep(forTimeInterval: 0.3)
      mark.yield()
    }
    await server.shutdown()
    mark.finish()
    var collected = 0
    for await _ in marks { collected += 1 }
    #expect(collected == 1, "shutdown() returned before the job queued ahead of it")
  }
}
