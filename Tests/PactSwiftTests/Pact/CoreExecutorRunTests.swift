import Foundation
import PactFFI
import PactSwift
import Testing

private enum RunEnding: CaseIterable, Sendable {
  case passes, bodyThrows, verificationFails, writeFails
}

/// What the body saw of its server.
private final class Seen {
  var watch: CleanupWatch?
}

private func runEnding(_ ending: RunEnding, pact: Pact, seen: Seen) async throws {
  try await pact.run(getUser) { server in
    // Awaited before the body goes on, so the watch exists long before the run's cleanup, which comes after the
    // body returns. The watch is registered while the server is alive, so its port is still this server's.
    seen.watch = await CleanupWatch.watch(port: server.port)
    switch ending {
    case .passes, .writeFails: _ = try await call(server, "/users/1")
    case .bodyThrows: throw URLError(.badURL)
    case .verificationFails: break
    }
  }
}

/// The events of the test below, in the order the main actor saw them.
@MainActor private final class EventLog {
  enum Event: Equatable {
    case bodyEntered, unrelatedFinished, released
  }

  private(set) var events: [Event] = []

  func record(_ event: Event) { events.append(event) }
}

/// Holds the core's queue still, and lets it go exactly once: resuming a queue that is not suspended crashes. No
/// thread is blocked while it holds.
@MainActor private final class CoreQueueGate {
  private let log: EventLog
  private var held = false
  private(set) var releasedByWatchdog = false

  init(log: EventLog) { self.log = log }

  func hold() {
    guard !held else { return }
    held = true
    PactCoreActor.queue.suspend()
  }

  func release(byWatchdog: Bool) {
    guard held else { return }
    held = false
    releasedByWatchdog = byWatchdog
    log.record(.released)
    PactCoreActor.queue.resume()
  }
}

@Suite(.timeLimit(.minutes(2))) struct CoreExecutorRunTests {
  /// Whatever ends a run, `run` itself stopped the server: the report of the cleanup that the run's server got, taken
  /// in that cleanup's own job, says it was the shutdown, that the core no longer knew the port, and that it had
  /// freed the pact handle. A dropped server's fallback is queued at the drop, before `run` returns, so it would
  /// report `.fallback` first.
  @Test(arguments: RunEnding.allCases)
  fileprivate func everyRunEndingRemovesTheServer(_ ending: RunEnding) async throws {
    try await withTemporaryDirectory { directory in
      let target: URL
      if ending == .writeFails {
        target = directory.appending(path: "not-a-directory")
        try Data("x".utf8).write(to: target)
      } else {
        target = directory
      }
      let pact = makePact(target)
      let seen = Seen()
      if ending == .passes {
        try await runEnding(ending, pact: pact, seen: seen)
      } else {
        let error = await thrownError { try await runEnding(ending, pact: pact, seen: seen) }
        if ending == .bodyThrows {
          // The body's own error comes back unchanged: no wrong request reached the server.
          #expect((error as? URLError)?.code == .badURL, "unexpected error \(String(describing: error))")
        } else {
          #expect(error is PactError, "unexpected error \(String(describing: error))")
        }
      }
      let watch = try #require(seen.watch, "the body never ran")
      let report = await watch.report
      #expect(report != nil, "run returned before its server was cleaned up")
      #expect(report?.path == .shutdown, "the server was dropped, not shut down")
      #expect(report?.stillRegistered == false, "the core still knew the mock server after its cleanup")
      #expect(report?.handleFreed == true, "the core still knew the pact handle after its cleanup")
    }
  }

  /// While the core's queue is held, the runs wait for it without holding threads: unrelated tasks still finish, and
  /// no run reaches its body before the queue runs its start job.
  ///
  /// A Swift job on an actor is an ordinary item on the actor's dispatch queue, and a hop to the actor is always
  /// enqueued, first in, first out, whatever the caller's priority. `suspend()` takes effect after the item that is
  /// running, so after it returns nothing from this queue runs until `resume()`.
  ///
  /// The test cannot run against the code before the queue existed, and it cannot prove that every run has parked
  /// before the unrelated tasks start: the short sleep, which starts once every run has started, is a pause and not a
  /// bound, and the whole process's core work stalls for it. A run that blocked its thread would take it from the
  /// cooperative pool, which has about one thread per core, with more than that many runs, so the unrelated tasks
  /// could not finish. That holds only because the runs and the unrelated tasks have the same priority: the pool lets
  /// higher-priority work through blocked lower-priority threads. A run that holds a thread can also stop the other
  /// runs from starting; the watchdog reports both. The watchdog releases the queue only if the unrelated tasks have
  /// not finished 90 s in, 30 s before the test's time limit. Runs that hold threads stop the unrelated tasks for
  /// good, not for a while, so any bound finds them, and this one fails the test only within 30 s of where its time
  /// limit would. It runs on the main queue, not the cooperative pool, and it is cancelled when the test ends. The
  /// failure is reported instead of hanging the other tests that share the queue.
  @MainActor @Test(.timeLimit(.minutes(2)))
  func runsWaitForTheCoreWithoutHoldingThreads() async throws {
    let log = EventLog()
    let gate = CoreQueueGate(log: log)
    let width = max(8, 2 * ProcessInfo.processInfo.activeProcessorCount)
    // Both kinds of task get this priority, so that blocked runs cannot be bypassed by higher-priority tasks.
    let priority = Task.currentPriority
    let (started, startedSink) = AsyncStream<Void>.makeStream()

    gate.hold()
    // Fires 30 s before the test's time limit, leaving the released runs time to finish. It is scheduled on the main
    // queue, not a global one: runs that hold their threads can use up the default-QoS threads a global queue needs
    // (on the simulator they did, and the watchdog never ran), while the main thread stays free while the test waits.
    // The closure is @Sendable, so it does not take the test's main-actor isolation by inference; it states it.
    let watchdog = DispatchWorkItem { @Sendable in
      MainActor.assumeIsolated { gate.release(byWatchdog: true) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(90), execute: watchdog)
    defer {
      watchdog.cancel()
      gate.release(byWatchdog: false)
    }

    let runs = (0..<width).map { index in
      Task.detached(priority: priority) {
        startedSink.yield()
        return try await withTemporaryDirectory { directory in
          try await makePact(directory, consumer: "web-\(index)").run(getUser) { server in
            await log.record(.bodyEntered)
            _ = try await call(server, "/users/1")
          }
        }
      }
    }
    // Waits until every run has started, however slow the machine is.
    var startedRuns = 0
    for await _ in started {
      startedRuns += 1
      if startedRuns == width { break }
    }
    // Gives the runs time to reach the queue. A pause, not a bound: nothing here waits for it to be enough.
    try await Task.sleep(for: .milliseconds(500))

    await withTaskGroup(of: Void.self) { unrelated in
      for _ in 0..<(4 * width) {
        unrelated.addTask(priority: priority) {
          _ = try? await Task.sleep(for: .milliseconds(1))
          await Task.yield()
        }
      }
    }
    log.record(.unrelatedFinished)
    gate.release(byWatchdog: false)
    for run in runs { try await run.value }

    #expect(
      !gate.releasedByWatchdog,
      "unrelated tasks did not finish while the core queue was held: runs are holding threads"
    )
    let events = log.events
    #expect(
      !events.prefix { $0 != .released }.contains(.bodyEntered),
      "a run reached its body before the core queue ran: it did not wait for the queue before its body"
    )
    let expected: [EventLog.Event] = [.unrelatedFinished, .released] + Array(repeating: .bodyEntered, count: width)
    #expect(events == expected)
  }
}
