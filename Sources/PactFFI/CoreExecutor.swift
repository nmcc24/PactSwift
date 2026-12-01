package import Dispatch

/// The one executor that calls into the Pact core's mock servers and pact handles.
///
/// The core serialises those functions on two process-wide mutexes, and `pactffi_cleanup_mock_server` waits up to
/// 100 ms while it holds one. Called straight from `async` code, they would block threads of Swift's cooperative
/// pool, and with many runs in flight that stalls every task in the process. So every function that takes either
/// mutex is isolated to this actor: only a thread of this queue ever waits for the core's locks. No function
/// isolated to this actor is `async`, so the actor never suspends in the middle of an operation.
///
/// The queue runs at default QoS to match the core's tokio workers, which it waits on during cleanup; a higher QoS
/// makes that wait a priority inversion (Thread Performance Checker runtime warning). The core builds its runtime,
/// and the threads that serve every mock server, on its first mock-server call, which therefore runs on this queue.
/// Those workers stay at default QoS whichever thread builds the runtime.
@globalActor
package actor PactCoreActor {
  package static let shared = PactCoreActor()

  /// The queue behind the actor.
  package static let queue = DispatchSerialQueue(label: "pactswift.pact-core", qos: .default)

  package nonisolated var unownedExecutor: UnownedSerialExecutor {
    unsafe Self.queue.asUnownedSerialExecutor()
  }
}
