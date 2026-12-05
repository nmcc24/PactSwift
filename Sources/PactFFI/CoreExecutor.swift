package import Dispatch

/// The one executor for the Pact core calls that take its locks.
///
/// The core serialises its mock-server and pact-handle functions on two process-wide mutexes (`MANAGER` and
/// `PACT_HANDLES`), and `pactffi_cleanup_mock_server` waits up to 100 ms while it holds one. Called straight from
/// `async` code, they would block threads of Swift's cooperative pool, and with many runs in flight that stalls every
/// task in the process. So every function that takes either mutex is isolated to this actor: starting, querying,
/// writing and stopping mock servers, and building and freeing pact handles. Only a thread of this queue ever waits
/// for the core's locks. The compiler enforces that for every such function except `PactHandle`'s `deinit`, which
/// checks the queue at run time, and `PactHandle` is not `Sendable`, so it cannot leave the actor. Calls that take
/// neither mutex (regex examples, matcher definitions, logging, the version) run on the caller's thread. No product
/// function isolated to this actor is `async`, so the actor never suspends in the middle of an operation.
///
/// The queue is configured at default QoS, the QoS of the core's tokio workers, which it waits on during cleanup; at
/// that QoS the wait is no priority inversion. Dispatch still raises the queue's thread while it runs a job from a
/// higher-priority caller (a main-actor test, say, or the task that dropped a server), and a cleanup in such a job
/// waits on a default-QoS worker from above default. A higher configured QoS would put every cleanup in that position
/// (Thread Performance Checker reports it as a priority inversion). The core builds its runtime on its first
/// mock-server call, which therefore runs on this queue; its workers stay at default QoS whichever thread builds it.
///
/// Thread Sanitizer (`swift test --sanitize=thread`, seen with Xcode 27.2) can report a "Swift access race" between two
/// jobs of this actor: both accesses under `swift::runJobInEstablishedExecutorContext`, on two GCD worker threads, with
/// no mutex. It is a false positive. Thread Sanitizer does not see the order that a `DispatchSerialQueue` executor puts
/// between the jobs it runs, so state isolated to this actor that two tasks reach with no other synchronisation between
/// them can be reported, in product code (`PactFileRegistry`) and in tests (`CleanupWatch`) alike. With
/// `dispatchPrecondition(condition: .onQueue(queue))` and an overlap trap in the reported functions, no reported access
/// ran off this queue and no two overlapped, and a 40-line actor on a `DispatchSerialQueue` gets the same report where
/// the same actor with the default executor gets none. `Documentation/RELEASING.md` says how the release check treats
/// these reports.
@globalActor
package actor PactCoreActor {
  package static let shared = PactCoreActor()

  /// The queue behind the actor.
  package static let queue = DispatchSerialQueue(
    label: "pactswift.pact-core", qos: .default, autoreleaseFrequency: .workItem)

  package nonisolated var unownedExecutor: UnownedSerialExecutor {
    unsafe Self.queue.asUnownedSerialExecutor()
  }
}
