# Core executor fix: execution brief (Revision 2)

Checked against `origin/main` at `e543976`, and against #26 at `ca02725`. This is read-only planning: nothing was pushed or commented.

## Revision 2 changes

This revision follows the independent review, `plans/core-executor-brief-review.md`, and the decisions the coordinator relayed.

**Must-fix items:**
- **M1.** The fallback cleanup in `deinit` now runs as `Task { @PactCoreActor in … }` and counts its cleanups per port (`RunningServer.fallbackCleanupCount(port:)`). As a result:
  - `everyRunEndingRemovesTheServer` now detects a missing `shutdown()`.
  - `deinitFallbackFreesServerAndHandle` proves that the fallback ran.
  - `shutdownWaitsForTheCore` uses a deterministic marker-ordering check.

  The spike checks that these jobs run in FIFO order. If they do not, the brief falls back to `queue.async` and to weaker wording (fallback S-j).
- **M2.** New probe `FFIProbe.coreWorkerQoS()` in `Sources/PactFFI` reads the QoS of the core's `tokio-runtime-worker` threads.
  - It runs in the spike, with a baseline, and in a permanent test.
  - If any worker runs below user-initiated after F1, that is a stop: F1 would then fix H2 but not H1.
  - D1 no longer states that the workers inherit their QoS as a fact.
  - The queue-QoS test is renamed for what it actually checks: the queue's QoS floor.
- **M3.** `deinitDoesNotWaitForTheCore` and `coreBusyDoesNotStallTheCooperativePool` are dropped, so no test blocks the shared queue for seconds any more. The only remaining blocker is 0.3 s, in `shutdownWaitsForTheCore`. In their place, `PactHandle.release` gets a runtime `dispatchPrecondition` (S2).
- **M4.**
  - AC2 now names the functions that take the core's locks. The two lock-free functions in `mock_server/mod.rs` are excluded.
  - AC8 now names one sentence, `S`, that must appear word for word, and one phrase that must appear in all four places.
- **M5.** #26 needs three edits, not one: `readExamples` becomes `async`, and both of its callers gain `try await`. The section "Merge order" covers both orders.

**Should-fix items:**
- **S1.** New invariant: no function in `Sources` isolated to `PactCoreActor` is `async`. It has a check (AC5) and a stop condition.
- **S2.** `PactHandle.release` gets a precondition that it runs on the core queue.
- **S3.** The DocC and the CHANGELOG are narrowed to "calls that start, query, write or stop mock servers". Regex example generation stays on the caller's thread.
- **S4.** F3's comments and the PR text say what the probe can and cannot show. F3 is not presented as a regression test for F1.
- **S5.** F4 reports "mismatches unavailable" when the mismatch read itself fails.
- **S6.** Verification needs three consecutive green CI runs **and** a required A/B on nmcc24's Mac under a saturated CPU, with fixed sample sizes and a decision rule.
- **S7.** The attribution rules are rewritten. See "Fixed rules".
- **S8.** AC6 lists every non-mechanical test edit. The spike's closure test asserts that it runs on the queue. `isRegistered` notes that it allocates.
- **Doc fix.** "Only this queue's thread" now reads "only a thread of this queue": dispatch has no dedicated thread.

**Decisions:**
- **Spike.** It runs on nmcc24's Mac from a local worktree, not on a GitHub branch. It is written below as a self-contained list of instructions.
- **Open questions 1, 3, 5 and 6.** The recommendations stand. The CHANGELOG wording is narrowed.
- **Follow-up.** The error-slot finding in `FFIError` is listed at the end as a separate follow-up, outside this PR.

## Inputs and sibling work

**Inputs:**
- the root-cause analysis `reviews/sim-timeouts-rca.md`, called "the RCA" below, with its fixes F1 to F4;
- the review `plans/core-executor-brief-review.md`;
- the house style of `plans/pr10-brief.md` and `plans/pr8-brief.md`;
- the pinned core: `pact_ffi-v0.5.13`, with pact_mock_server at commit `cb03341`.

**Sibling work:**
- **#26** (`test/golden-regression`). `Tests/PactSwiftTests/Regression/Golden.swift` calls `RunningServer.writePact(port:to:overwrite:)` synchronously from `readExamples(of:in:golden:)` (`:363`). Its two callers are at `:398` and `:425`, both inside `Pact.run` bodies. #26 also changes `build.yml` and `Support/RoundTrip.swift`, which this PR does not touch.
- **#27** (`ci/simulator-failure-details`). It changes only the simulator step of `build.yml`. It should merge before this PR (Q1).

## Goal

The goal is to make the iOS simulator job reliable by fixing the product bug the RCA found:
- PactSwift makes blocking calls into the Pact core from `async` code.
- The core serialises those calls on two process-wide mutexes, `MANAGER` and `PACT_HANDLES`.
- `pactffi_cleanup_mock_server` waits up to 100 ms while it holds `MANAGER`.
- On a 3-vCPU hosted runner the cooperative pool has 3 threads, so a few runs waiting on those mutexes stall every `Task.sleep`, continuation and timer in the process.

The four fixes:
- **F1.** Run every core call that takes either mutex on one dedicated serial executor at `.userInitiated`.
- **F2.** Say exactly what "the server is shut down" means.
- **F3.** Make `missingDoneTimesOut` check the core's state instead of racing for a refused port.
- **F4.** Make a stalled core round trip report which side stalled.

The public API keeps every signature: `Pact`, `Pact.run`, the deprecated completion-handler `run`, `MockServer` and `PactFileWriter`. Every signature change is at `package` level, in `PactFFI`.

## Fixed rules (carry into every commit)

**Toolchain and settings:**
- Xcode 27.2, Swift tools 6.4, Swift 6 language mode.
- Floor iOS 17 / macOS 14, so no `Mutex` and no `Synchronization`. arm64 only.
- `NonisolatedNonsendingByDefault` is on: a plain `async` function that is not isolated runs in its caller's isolation.
- Warnings are errors, and `.strictMemorySafety()` is on.

**Code rules:**
- `unsafe`, `Unsafe*Pointer` and `@unchecked` appear only in `Sources/PactFFI`. `Scripts/check-unsafe` also scans tests, comments and DocC, so the word "unsafe" must not appear anywhere in `Sources/PactSwift` or in test files.
- These are forbidden everywhere: `nonisolated(unsafe)`, `assumeIsolated`, `DispatchQueue.sync` / `.sync {`, `DispatchSemaphore`, `NSLock`, `os_unfair_lock`, and any other lock. If one seems necessary, stop.
- **Actor invariant (S1).** No function in `Sources` that is isolated to `PactCoreActor` is `async`, and none contains an `await`. This is what keeps the actor free of reentrancy and deadlock. Test helpers may be `async`.
- Every throwing API in `Sources` uses typed throws.
- The identifier `Any` does not appear. `any Error` and `any Actor` are fine.
- No force-unwraps.

**Test rules:**
- New tests use Swift Testing.
- Never skip a test, mark it `.disabled`, wrap it in `withKnownIssue`, or weaken it.
- Never raise a timing bound. The `elapsed < .seconds(5)` and `< .seconds(10)` checks in `CompletionRunTests` stay as they are.
- `ParallelRunTests` keeps its 200 runs with 32 in flight.

**Off limits:** do not touch `.github/`, `Package.swift` or `Scripts/`.

**Commits and pushes:**
- Commit titles are semantic.
- Every commit builds and passes CI.
- Fixes go in `fixup! <planned title>` commits, which are squashed before merge only with nmcc24's approval.
- Merges are rebase-only.
- Never force-push without nmcc24's approval at the time.

**Attribution (S7):**
- **Trailer.** Each commit message ends with exactly one trailer: `Co-Authored-By: Claude <model> <noreply@anthropic.com>`. Replace `<model>` with the executor's own model name as its environment gives it, for example `Claude Sonnet 5.5`.
- **No claude.ai links** in commits, code or PR text. The one exception is the fixed footer below.
- **No real names.** Name a person only as `nmcc24`.

**PR body:**
- It follows `.github/PULL_REQUEST_TEMPLATE.md`: an intro paragraph, then `# 📝 Summary of Changes`, `# ⚠️ Items of Note`, and `# 🧐🗒 Reviewer Notes` with `## 💁 Example` and `## 🔨 How To Test`.
- It ends with exactly these lines:

  ```
  <!-- claude-projects-attribution: {"github_login":"nmcc24"} -->

  ---
  _Generated by [Claude Code](https://claude.ai/code)_
  ```

**Tools:**
- The executor's container has no Swift toolchain, so CI is the compiler.
- Use `gh api` REST only. GraphQL is refused, so `gh pr` and `gh run` are not available.
- Check runs: `gh api repos/nmcc24/PactSwift/commits/<sha>/check-runs`.
- Job logs: `gh api repos/nmcc24/PactSwift/actions/jobs/<id>/logs`.
- Work on nmcc24's Mac (the spike, local CI, the A/B) is requested through the coordinator.

## Design decisions

### D1. A global actor, not a hand-rolled queue hop

The design is `@globalActor package actor PactCoreActor`. Its `unownedExecutor` is a `DispatchSerialQueue` at `.userInitiated`.

A `withCheckedContinuation { queue.async { … } }` helper was rejected, for these reasons.

**Enforcement:**
- With a global actor, a synchronous call to an isolated core function from anywhere else does not compile.
- So no new call site can slip back into blocking the pool. A compile-failure fixture pins this.
- With a helper, nothing stops a direct `pactffi_*` call.

**Ownership:**
- An escaping `queue.async` closure cannot capture a noncopyable `PactHandle` or `RunningServer`.
- An isolated function, by contrast, returns `RunningServer` (it is `Sendable`) and keeps `throws(FFIError)`.
- A continuation would erase that error type to `any Error`.

**Atomicity:**
- `PactFileRegistry` can become isolated to the same actor and keep its synchronous write, with no `await` (D5).

**Ordering:**
- Both the actor's jobs and the fallback cleanup in `deinit` go to one queue.
- The spike confirms FIFO order between a fallback job and a later actor job. That is what makes `deinitFallbackFreesServerAndHandle` and `everyRunEndingRemovesTheServer` deterministic.

**A task executor preference was also rejected.** It does not apply to code isolated to an actor, so a `@MainActor` caller would still make its synchronous FFI calls on the main thread.

**Why `.userInitiated`, and what is verified:**
- The core builds its tokio runtime on the first `MANAGER` call. Every one of `create`, `matched`, `mismatches`, `cleanup` and `write_pact_file` does `get_or_insert_with(ServerManager::new)` (`server_manager.rs:67-75`).
- After F1, that first call always runs on a thread of this queue, at the queue's QoS or higher.
- Whether the runtime's `std::thread` workers **inherit** that QoS on Darwin is **not verified**. The RCA lists it as open.
- The spike measures it before and after F1, and `coreWorkersRunAtUserInitiatedOrHigher` pins it (M2).
- If the workers do not inherit it, F1 fixes H2 but not H1. That is a stop condition, and the case for the upstream issue (Q5).

**Deadlock:**
- The actor's functions are all synchronous (S1), so the actor never suspends mid-operation and is never reentered.
- The queue blocks only on tokio: `block_on` in `create`, the 100 ms `recv_timeout` in `cleanup`, and the file merge in `write`. Tokio never waits for the queue: the request path takes neither mutex, and logging goes to the stderr sink.
- Serialising everything on one queue also removes any lock-order risk between `create` (which takes `PACT_HANDLES`, then `MANAGER`) and `cleanup`.

### D2. Which core calls move

Only `pact_ffi/src/mock_server/mod.rs` and `mock_server/handles.rs` take `MANAGER` or `PACT_HANDLES`.

**The functions that take a lock**, as used by PactSwift:
- `MANAGER`:
  - `pactffi_create_mock_server_for_transport`, which takes both locks;
  - `pactffi_mock_server_matched`;
  - `pactffi_mock_server_mismatches`;
  - `pactffi_cleanup_mock_server`;
  - `pactffi_write_pact_file`.
- `PACT_HANDLES`:
  - `pactffi_new_pact`, `pactffi_with_specification`, `pactffi_with_pact_metadata`;
  - `pactffi_new_interaction`, `pactffi_given`, `pactffi_given_with_params`;
  - `pactffi_with_request`, `pactffi_with_query_parameter_v2`, `pactffi_with_header_v2`, `pactffi_with_body`, `pactffi_response_status`;
  - `pactffi_free_pact_handle`;
  - `pactffi_handle_get_pact_spec_version`.

**How each Swift entry point changes:**

| Swift entry point | F1 |
|---|---|
| `PactHandle.init`, `add`, `start(tls:)`, `start(address:port:transport:)` | `@PactCoreActor` |
| `PactHandle.deinit` → `release` | stays synchronous. `release` starts with `dispatchPrecondition(.onQueue(PactCoreActor.queue))` (S2): product code drops a handle only on the actor, and tests that use handles are `@PactCoreActor`. |
| `RunningServer.mismatches`, `allRequestsMatched`, `writePact` | `@PactCoreActor` statics, by port. The instance versions become `async` wrappers. |
| `RunningServer.deinit` | an awaited `shutdown()`, plus a fallback that does not block (D3) |
| `FFIProbe.handleExists`, `freedHandle` | `@PactCoreActor` |
| `FFIProbe.serverExists` | deleted. `@PactCoreActor package static func RunningServer.isRegistered(port:)` replaces it. |

**What stays put**, because it takes no core mutex:
- `RegexExample.generate` (`pactffi_generate_regex_value`, `mod.rs:530-575`). It uses only `regex_syntax` and `rand_regex`, and stays on the caller's thread inside `interaction.payload(examples:)`.
- `RunningServer.tlsCACertificate` (`pactffi_get_tls_ca_certificate`, `mod.rs:105`), which is an `include_str!` copy.
- `PactLogging.bootstrap` and `PactLogging.error`.
- `PactCore.version`.
- `DateFormatProbe`: `matching.rs`, `models/expressions.rs` and `models/generators.rs` take neither lock.
- `FFIError.coreMessage`. `LAST_ERROR` is `thread_local!`, and a serial queue has no fixed thread. So **never put an `await` between a `FFIError.coreMessage()` snapshot and the core call it brackets.**

### D3. Noncopyable ownership across `async`: `shutdown()` and the fallback

**`shutdown()`:**
- `RunningServer` gets `package consuming func shutdown() async`.
- It copies `port` and `pact`, calls `discard self`, and awaits a `@PactCoreActor` static. Only `UInt16` values cross the boundary.
- `Pact.run` awaits it on every path, through a single exit built on `Result`.

**The fallback in `deinit`:**
- A `deinit` cannot `await` and must not block.
- It starts `Task { @PactCoreActor in … }`, capturing only `port` and `pact`. That task increments `fallbackCleanups[port]` and runs `cleanUp`.
- Under Swift 6, `Task.init` takes an `@isolated(any)` closure and enqueues it straight on the actor's executor, which is this queue. The spike verifies the FIFO behaviour this relies on.
- `cleanUp` is `private`, synchronous, not isolated, and starts with `dispatchPrecondition(.onQueue(PactCoreActor.queue))`.
- `Pact.run` never reaches the fallback. Tests can tell the two paths apart through `fallbackCleanupCount(port:)` (M1a).

**Instance methods:**
- `mismatches()`, `allRequestsMatched` and `writePact(to:overwrite:)` become `async` wrappers that are not isolated.
- They run in the caller's isolation and hop to the actor with the port only. A noncopyable value is never borrowed across the boundary.

**The one noncopyable value that crosses** is the `RunningServer` that `startServer` returns. That is covered by the spike and by fallback S-a.

**`PactHandle`:**
- `init`, `add` and `start` are `@PactCoreActor`. `abandon()` stays as it is, because it makes no core call.

### D4. Composing with the caller's isolation

`Pact.run` keeps `isolation: isolated (any Actor)? = #isolation`, and `body` still runs in the caller's isolation.

For a `@MainActor` test, the sequence is:

| Step | Where it runs |
|---|---|
| start | core actor |
| `body` | main actor |
| verdict (the reads go to the core actor) | main actor |
| write | core actor |
| shutdown | core actor |
| return | main actor |

- A non-`Sendable` `R` and non-`Sendable` captures stay in `run`'s isolation, inside the `Result`.
- Actor hops are not cancellation points, so a cancelled task still awaits `shutdown()`.

These existing tests must pass unchanged:
- `RunTests.mainActorBody` and `RunTests.nonSendableCapture`;
- `CompletionRunTests.mainActorTestFunctionIsNotBlocked`, `CompletionRunTests.nonSendableCapture` and `CompletionRunTests.cancellationEndsTheWait`;
- `XCTestRunTests`.

### D5. `PactFileRegistry` moves onto the core actor

If the registry stayed its own actor and awaited the now-isolated `writePact`, reentrancy would break it in two ways:
- Two first writes could both compute `overwrite = (files[key] == nil)`, and the second reset would then drop the first run's interactions.
- Step 3's conflict check could also miss a conflicting write that is still in flight.

So the declaration becomes `@PactCoreActor final class PactFileRegistry`, with a synchronous `write` whose body is unchanged. Adding any `await` inside it is a stop condition (S1).

## Step 0: the spike, on nmcc24's Mac (instruction list for a Mac session)

**Purpose.** On Swift 6.4, under strict memory safety, `Sendable` checking and `NonisolatedNonsendingByDefault`, on macOS and on the iOS simulator, prove that:
- every construct the design relies on compiles;
- the FIFO ordering the tests depend on holds;
- the core's tokio workers run at user-initiated QoS or higher when the first core call is made on the actor.

Nothing is pushed, and nothing is committed outside the local worktree.

### 1. Set up

```bash
cd <the PactSwift clone>
git fetch origin
git worktree add --detach ../pactswift-spike origin/main
cd ../pactswift-spike
xcodebuild -version; swift --version     # report: Xcode 27.2 expected
```

### 2. Create `Sources/PactFFI/CoreExecutor.swift`

Use exactly the code in commit 1 below, under "`Sources/PactFFI/CoreExecutor.swift` (new)".

### 3. Add the worker-QoS probe

Append this to `Sources/PactFFI/FFIProbe.swift`. It is the final code, used again in commit 1. Add `internal import Darwin` at the top of the file if the compiler asks for it.

```swift
extension FFIProbe {
  /// The QoS classes of the core's tokio worker threads (`tokio-runtime-worker`), read from every thread of this
  /// process. Empty before the core has built its runtime. Only tests use it.
  static func coreWorkerQoS() -> [UInt32] {
    var list: thread_act_array_t?
    var count: mach_msg_type_number_t = 0
    guard unsafe task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let threads = unsafe list else {
      return []
    }
    defer {
      for index in 0..<Int(count) { _ = unsafe mach_port_deallocate(mach_task_self_, threads[index]) }
      _ = unsafe vm_deallocate(
        mach_task_self_,
        vm_address_t(UInt(bitPattern: threads)),
        vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
    }
    var classes: [UInt32] = []
    for index in 0..<Int(count) {
      guard let thread = unsafe pthread_from_mach_thread_np(threads[index]) else { continue }
      var name = [CChar](repeating: 0, count: 64)
      guard unsafe pthread_getname_np(thread, &name, name.count) == 0 else { continue }
      let text = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
      guard text == "tokio-runtime-worker" else { continue }
      var qos = QOS_CLASS_UNSPECIFIED
      var relative: Int32 = 0
      guard unsafe pthread_get_qos_class_np(thread, &qos, &relative) == 0 else { continue }
      classes.append(qos.rawValue)
    }
    return classes
  }
}
```

Adapt the pointer conversions to whatever the compiler accepts. `unsafe` is allowed in this file. Do not change the logic.

### 4. Create `Tests/PactFFITests/CoreExecutorSpikeTests.swift`

This file is spike-only. It must not contain the word "unsafe".

```swift
import Foundation
@testable import PactFFI
import Testing

/// RunningServer's shape, without the core.
private struct Token: ~Copyable, Sendable {
  let port: UInt16
  @PactCoreActor static var fallbacks: [UInt16: Int] = [:]
  deinit {
    let port = port
    Task { @PactCoreActor in
      Token.fallbacks[port, default: 0] += 1
      Token.release(port)
    }
  }
  consuming func shutdown() async {
    let port = port
    discard self
    await Token.stop(port)
  }
  func value() async throws(FFIError) -> UInt16 { try await Token.read(port) }
  @PactCoreActor static func stop(_ port: UInt16) { release(port) }
  @PactCoreActor static func read(_ port: UInt16) throws(FFIError) -> UInt16 {
    guard port != 0 else { throw .mockServerNotFound(port: port) }
    return port
  }
  private static func release(_ port: UInt16) {
    dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))
  }
}

@PactCoreActor private func makeToken(_ port: UInt16) throws(FFIError) -> Token { Token(port: port) }
@PactCoreActor private func fallbacks(_ port: UInt16) -> Int { Token.fallbacks[port, default: 0] }
@PactCoreActor private func onTheActor() {}
@PactCoreActor private func queueQoS() -> UInt32 { qos_class_self().rawValue }
private func use(_ token: borrowing Token, isolation: isolated (any Actor)? = #isolation) async throws(FFIError) -> UInt16 {
  try await token.value()
}
@PactCoreActor private final class Counter {
  static let shared = Counter()
  private var value = 0
  func next() -> Int { value += 1; return value }
}

/// Today's synchronous API, called wherever the caller runs.
private func startAndDropHere() throws {
  let handle = try PactHandle(consumer: "spike", provider: "core", pactSwiftVersion: testPactSwiftVersion)
  try handle.add(simpleInteraction("a ping"))
  let server = try handle.start(tls: false)
  _ = server.port
}
@PactCoreActor private func startAndDropOnTheActor() throws { try startAndDropHere() }

private func count(_ marks: AsyncStream<Void>) async -> Int {
  var total = 0
  for await _ in marks { total += 1 }
  return total
}

@Suite struct CoreExecutorSpikeTests {
  @Test func crossesFromANonisolatedTask() async throws {
    let token = try await makeToken(7)
    #expect(try await use(token) == 7)
    await token.shutdown()
    #expect(await fallbacks(7) == 0)
  }

  @MainActor @Test func crossesFromTheMainActor() async throws {
    let token = try await makeToken(17)
    #expect(try await use(token) == 17)
    await token.shutdown()
  }

  @PactCoreActor @Test func isolatedSyncTest() throws {
    let token = try makeToken(8)
    _ = consume token
  }

  @PactCoreActor @Test func isolatedClosureInheritsTheActor() async throws {
    try await withTemporaryDirectory { _ in
      dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))
      try startAndDropHere()
    }
  }

  @Test func droppedOffTheActorRunsTheFallbackFirst() async throws {
    let token = try await makeToken(9)
    _ = consume token
    #expect(await fallbacks(9) == 1)   // FIFO: the fallback Task ran before this later actor call
  }

  @Test func queueBlockRunsBeforeALaterActorJob() async {
    for round in 0..<100 {
      let (marks, mark) = AsyncStream<Void>.makeStream()
      PactCoreActor.queue.async {
        if round == 0 { Thread.sleep(forTimeInterval: 0.2) }
        mark.yield()
      }
      await onTheActor()
      mark.finish()
      #expect(await count(marks) == 1, "round \(round)")
    }
  }

  @Test func isolatedTaskRunsBeforeALaterActorJob() async {
    for round in 0..<100 {
      let (marks, mark) = AsyncStream<Void>.makeStream()
      Task(priority: round.isMultiple(of: 2) ? .background : .high) { @PactCoreActor in mark.yield() }
      await onTheActor()
      mark.finish()
      #expect(await count(marks) == 1, "round \(round)")
    }
  }

  @Test func queueQoSFloor() async {
    let raw = await Task(priority: .background) { await queueQoS() }.value
    #expect(raw >= QOS_CLASS_USER_INITIATED.rawValue)
  }

  @Test func isolatedClassSingleton() async {
    #expect(await Counter.shared.next() >= 1)
  }
}

/// Run alone, so that its first core call builds the runtime.
@Suite struct CoreExecutorSpikeWorkers {
  @Test func workersAfterAFirstCallOnTheActor() async throws {
    try await startAndDropOnTheActor()
    let classes = FFIProbe.coreWorkerQoS()
    print("SPIKE workers after a first call on the actor: \(classes.map { String($0, radix: 16) })")
    #expect(!classes.isEmpty)
    #expect(classes.allSatisfy { $0 >= QOS_CLASS_USER_INITIATED.rawValue })
  }
}

/// Run alone. It records whether workers inherit a background caller's QoS: evidence for H1, not a gate.
@Suite struct CoreExecutorSpikeBaseline {
  @Test func workersAfterAFirstCallFromABackgroundTask() async throws {
    try await Task(priority: .background) { try startAndDropHere() }.value
    let classes = FFIProbe.coreWorkerQoS()
    print("SPIKE workers after a first call from a background task: \(classes.map { String($0, radix: 16) })")
    #expect(!classes.isEmpty)
  }
}
```

### 5. Run (each `swift test --filter` is a fresh process)

```bash
swift build --build-tests 2>&1 | tee spike-build.log
swift test --filter CoreExecutorSpikeWorkers 2>&1 | tee spike-workers-macos.log
swift test --filter CoreExecutorSpikeBaseline 2>&1 | tee spike-baseline-macos.log
swift test --filter CoreExecutorSpikeTests 2>&1 | tee spike-tests-macos.log
Scripts/check-unsafe
UDID="$(Scripts/ci-simulator 'iOS 27.2')"
for suite in CoreExecutorSpikeWorkers CoreExecutorSpikeBaseline CoreExecutorSpikeTests; do
  xcodebuild test -scheme PactSwift -destination "id=$UDID" -only-testing:"PactFFITests/$suite" \
    SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES 2>&1 | tee "spike-$suite-sim.log"
done
```

### 6. Report back, then clean up

**Report:**
- the versions;
- whether the build succeeded, and every diagnostic it printed;
- pass or fail for each spike test on both platforms;
- the two `SPIKE workers` lines on both platforms (hex: `0x19` is user-initiated, `0x21` user-interactive, `0x15` default, `0x11` utility, `0x09` background);
- which fallbacks were applied, and the diagnostic that triggered each one.

**Clean up:** `cd .. && git worktree remove --force pactswift-spike`.

### Spike fallbacks

Apply one fallback, run again, and record it.

| | Symptom | Fallback |
|---|---|---|
| S-a | Returning the noncopyable `Token`/`RunningServer` from an isolated function is rejected | The isolated start returns a copyable `package struct StartedServer: Sendable { let port: UInt16; let pact: UInt16; let tls: Bool }`. The caller wraps it at once with `package init(adopting started: StartedServer)` on `RunningServer`, with no `await` or `throw` in between. |
| S-b | `consuming … async` with `discard self` is rejected | Add `package consuming func shutdownTicket() -> ShutdownTicket`, which is synchronous, copies the values, discards `self` and returns a `Sendable` ticket. Then call `await ticket.perform()`, which is isolated. |
| S-c | Swift Testing rejects `@PactCoreActor @Test` | Keep the tests non-isolated, and move their core sections into `@PactCoreActor private func` helpers. |
| S-d | The closure in `isolatedClosureInheritsTheActor` traps or does not compile | Same as S-c, for the `withTemporaryDirectory` tests. |
| S-e | `Counter.shared` is rejected | `nonisolated init()` |
| S-f | `asUnownedSerialExecutor()` or the probe raises a memory-safety diagnostic | Add the `unsafe` the compiler asks for. That is allowed in `Sources/PactFFI`. |
| S-g | A `dispatchPrecondition` traps: actor jobs are not running on the queue | **Stop.** |
| S-h | `queueQoSFloor` fails | **Stop.** Report the value. |
| S-i | Something needs a forbidden construct | **Stop.** |
| S-j | `queueBlockRunsBeforeALaterActorJob` passes, but `isolatedTaskRunsBeforeALaterActorJob` or `droppedOffTheActorRunsTheFallbackFirst` fails | The fallback in `deinit` uses `PactCoreActor.queue.async { cleanUp(…) }` with no counter. `fallbackCleanupCount` goes, and option (b) applies: `everyRunEndingRemovesTheServer` proves only "the server is gone when `run` returns", and the "every path" property rests on the single `Result` exit plus review (AC4 is reworded the same way). |
| S-k | `queueBlockRunsBeforeALaterActorJob` fails | **Stop.** The dispatch queue is not FIFO with its actor jobs, so D1's ordering argument does not hold. |
| S-l | `workersAfterAFirstCallOnTheActor` finds a worker below `0x19`, or finds no workers | **Stop.** F1 fixes H2 but not H1. nmcc24 decides between going ahead for H2 alone and filing the upstream issue (Q5). |

## Branch, title, PR

- Create the branch `fix/core-executor` from `origin/main` after the spike passes. Run `git fetch origin` first.
- Title: `fix: Run every Pact core call on one serial executor`.
- Open the PR as a draft: `gh api -X POST repos/nmcc24/PactSwift/pulls -f title=... -f head=fix/core-executor -f base=main -F draft=true -F body=@<file>`.
- Push one commit at a time, and wait for green before pushing the next.
- Mark the PR ready once verification passes. Do not merge: an independent Opus review comes first.

## Commits

### 1. `fix: Run every Pact core call on one serial executor`

This commit changes isolation and adapts every call site, so that it builds. New tests come in commit 2.

#### `Sources/PactFFI/CoreExecutor.swift` (new)

```swift
package import Dispatch

/// The one executor that calls into the Pact core's mock servers and pact handles.
///
/// The core serialises those functions on two process-wide mutexes, and `pactffi_cleanup_mock_server` waits up to
/// 100 ms while it holds one. Called straight from `async` code, they would block threads of Swift's cooperative
/// pool, and with many runs in flight that stalls every task in the process. So every function that takes either
/// mutex is isolated to this actor: only a thread of this queue ever waits for the core's locks. No function
/// isolated to this actor is `async`, so the actor never suspends in the middle of an operation.
///
/// The queue runs at user-initiated QoS. The core builds its runtime, and the threads that serve every mock
/// server, on its first mock-server call, which therefore runs on this queue.
@globalActor
package actor PactCoreActor {
  package static let shared = PactCoreActor()

  /// The queue behind the actor.
  package static let queue = DispatchSerialQueue(label: "pactswift.pact-core", qos: .userInitiated)

  package nonisolated var unownedExecutor: UnownedSerialExecutor {
    Self.queue.asUnownedSerialExecutor()
  }
}
```

#### `Sources/PactFFI/PactHandle.swift`

- **Signatures.** Add `@PactCoreActor` to `init(consumer:provider:pactSwiftVersion:)`, `add(_:)`, `start(tls:)` and `start(address:port:transport:)`. Put each attribute on the declaration's own line: the AC5 grep relies on that.
- **`release(_:)`.** Make `dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))` its first statement (S2).
- **Doc comment.** Add to the type's doc comment: "All of its core calls run on ``PactCoreActor``; product code creates, fills and starts a handle in one isolated function, so a handle is only ever dropped on the actor."
- **Unchanged:** `abandon()`, `deinit`, and the private helpers.

#### `Sources/PactFFI/MockServerHandle.swift`

`RunningServer` becomes the code below. `MismatchPayload` is unchanged.

```swift
/// A running mock server. It owns the server and the pact handle it was started from. Its owner ends it with
/// ``shutdown()``, which `Pact.run` awaits on every path; a server dropped without it is still cleaned up, later, on
/// the core's executor. It is not copyable, so there is exactly one owner.
///
/// A noncopyable local may be destroyed after its last use, not at the end of its scope. Keep using the server after
/// the awaits that need it alive (for example `await server.mismatches()`), or end it with `shutdown()`.
package struct RunningServer: ~Copyable, Sendable {
  package let port: UInt16
  package let tls: Bool
  let pact: UInt16

  init(port: UInt16, pact: UInt16, tls: Bool) { … unchanged … }

  package var allRequestsMatched: Bool { get async { await Self.allRequestsMatched(port: port) } }
  package func mismatches() async throws(FFIError) -> [MismatchPayload] { try await Self.mismatches(port: port) }
  package func writePact(to directory: String, overwrite: Bool) async throws(FFIError) {
    try await Self.writePact(port: port, to: directory, overwrite: overwrite)
  }

  @PactCoreActor package static func allRequestsMatched(port: UInt16) -> Bool { pactffi_mock_server_matched(Int32(port)) }
  @PactCoreActor package static func mismatches(port: UInt16) throws(FFIError) -> [MismatchPayload] { … today's body … }
  @PactCoreActor package static func writePact(port: UInt16, to directory: String, overwrite: Bool) throws(FFIError) { … unchanged … }

  /// Whether the core still knows a mock server on `port`. `shutdown()` removes it before the port is closed. On a
  /// registered port each call stores one more copy of the mismatches text in the server, freed at cleanup.
  @PactCoreActor package static func isRegistered(port: UInt16) -> Bool {
    unsafe pactffi_mock_server_mismatches(Int32(port)) != nil
  }

  /// How many servers on `port` the fallback in `deinit` cleaned up. Only tests read it, to tell an awaited
  /// `shutdown()` from the fallback; `Pact.run` never reaches the fallback, so this stays empty in product use.
  @PactCoreActor package static func fallbackCleanupCount(port: UInt16) -> Int { fallbackCleanups[port, default: 0] }
  @PactCoreActor private static var fallbackCleanups: [UInt16: Int] = [:]

  package static func tlsCACertificate() throws(FFIError) -> String { … unchanged … }

  /// Stops the server, removes it from the core and frees its pact handle. Before `run` returns or throws, the mock
  /// server is stopped and removed from the Pact core; the core closes its port asynchronously, so a request sent
  /// right afterwards can still connect briefly.
  package consuming func shutdown() async {
    let port = port
    let pact = pact
    discard self
    await Self.stop(port: port, pact: pact)
  }

  @PactCoreActor private static func stop(port: UInt16, pact: UInt16) { cleanUp(port: port, pact: pact) }

  /// Reached only when the owner dropped the server without `shutdown()`. A deinit cannot wait and must not block
  /// its thread on the core, so the cleanup is queued on the core's executor.
  deinit {
    let port = port
    let pact = pact
    Task { @PactCoreActor in
      RunningServer.fallbackCleanups[port, default: 0] += 1
      RunningServer.cleanUp(port: port, pact: pact)
    }
  }

  /// On the core's queue only.
  private static func cleanUp(port: UInt16, pact: UInt16) {
    dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))
    if !pactffi_cleanup_mock_server(Int32(port)) {
      PactLogging.error("pactffi_cleanup_mock_server did not find a mock server on port \(port)")
    }
    PactHandle.release(pact)
  }
}
```

- `shutdown`, `deinit` and `cleanUp` stay in the struct's own body: `discard self` requires that.
- Under S-j, the `deinit` uses `PactCoreActor.queue.async { RunningServer.cleanUp(port: port, pact: pact) }`, and the counter and `fallbackCleanupCount` are dropped.

#### `Sources/PactFFI/FFIProbe.swift`

- Delete `serverExists(port:)`.
- Make `handleExists(_:)` and `freedHandle()` `@PactCoreActor`.
- Add `coreWorkerQoS()` from the spike.
- Update the doc comment: tests reach these through `@testable import`. `RunningServer.isRegistered` is `package` so that `PactSwiftTests` can use it.

#### `Sources/PactSwift/Pact.swift`

Replace everything from `// 2.` to the end of `run`:

```swift
    // 2. The pact in the core, and the server, on the core's executor.
    let server = try await Self.startServer(payloads, consumer: consumer, provider: provider, tls: transport == .https)

    // 3.–5. The body, the verdict and the write, while the server is alive.
    let outcome: Result<R, PactError>
    do throws(PactError) {
      outcome = .success(try await serve(server, interactions, isolation: isolation, body))
    } catch {
      outcome = .failure(error)
    }

    // 6. On every path, the core stops the server and forgets it before run returns or throws.
    await server.shutdown()
    return try outcome.get()
  }

  /// Steps 3 to 5 of `run`. It borrows the server, so `run` alone ends it.
  private func serve<R>(
    _ server: borrowing RunningServer,
    _ interactions: [Interaction],
    isolation: isolated (any Actor)?,
    _ body: (MockServer) async throws -> R
  ) async throws(PactError) -> R {
    let mock = try mockServer(on: server.port)
    let result: R
    do {
      result = try await body(mock)
    } catch {
      let seenSoFar = (try? await server.mismatches()) ?? []
      throw .body(error, mismatches: seenSoFar.map { Mismatch($0) })
    }
    let seen: [MismatchPayload]
    do throws(FFIError) {
      seen = try await server.mismatches()
    } catch {
      throw PactError(mismatchFailure: error)
    }
    let matched = await server.allRequestsMatched   // not inside `||`: its right side cannot await
    if !seen.isEmpty || !matched {
      throw .verificationFailed(mismatches: seen.map { Mismatch($0) })
    }
    try await writer.write(
      port: server.port, directory: directory, consumer: consumer, provider: provider, interactions: interactions)
    return result
  }

  @PactCoreActor private static func startServer(
    _ payloads: [InteractionPayload],
    consumer: String,
    provider: String,
    tls: Bool
  ) throws(PactError) -> RunningServer {
    … today's startServer body, with `tls: tls` …
  }
```

- **Compile fallback.** If the `borrowing` parameter of `serve` is rejected, inline steps 3 to 5 into `run` inside `do throws(PactError) { … } catch { await server.shutdown(); throw error }`, then call `await server.shutdown()` after the block. Any other ownership error: stop.
- **DocC for `run`.** After the isolation sentence, add:
  - "Calls that start, query, write or stop mock servers run on an executor of their own, never on the caller's thread or Swift's cooperative thread pool, so many parallel runs do not hold up other tasks." (S3)
  - Sentence **S**: "Before `run` returns or throws, the mock server is stopped and removed from the Pact core; the core closes its port asynchronously, so a request sent right afterwards can still connect briefly."

#### `Sources/PactSwift/PactFileWriter.swift`

- The declaration becomes `@PactCoreActor final class PactFileRegistry`. `write` stays synchronous, and its body is unchanged.
- New doc comment: "Serialises the writes of the process and remembers what each pact file got. It is isolated to the Pact core's executor, where the write runs, so each write is atomic with its bookkeeping (no `await` inside)."
- `PactFileWriter.write` is unchanged.

#### Test call sites

**`Support/HTTP.swift`:**
- `seedPact` becomes `@PactCoreActor func seedPact(…) async throws`.
- Its last statement is `await server.shutdown()`, which replaces the keep-alive `_ = try server.mismatches()` and its comment.
- Callers become `try await seedPact(…)`: three in `PactFileWriterTests.swift`, one in `ParallelRunTests.swift`.

**`ParallelRunTests.swift`:** the comment "every call into the core takes its global lock" becomes "every call into the core runs on its one executor".

**`Support/CoreRoundTrip.swift`:**
- Add `@PactCoreActor private func coreStart(_ payload: InteractionPayload) throws -> RunningServer`.
- Add a non-isolated `coreExchange(_ server: borrowing RunningServer, sending:writingPactTo:) async throws -> CoreServed`, which awaits the wrappers.
- `coreServe` builds a `Result<CoreServed, any Error>` and then calls `await server.shutdown()` on every path. F4 comes in commit 5.

**`Tests/PactFFITests/MockServerTests.swift`, `CStringTests.swift`:**
- Add `@PactCoreActor` to every test that uses `PactHandle`, `RunningServer` or `FFIProbe`. `loggingBootstrapIsIdempotent` stays as it is.
- Add `await` before the wrapper calls.
- Replace `FFIProbe.serverExists(port:)` with `RunningServer.isRegistered(port:)`.
- Split `freesServerAndHandleOnDeinit` into:
  - `shutdownFreesServerAndHandle`: the first half, ending in `await server.shutdown()`, then `!isRegistered`, `!handleExists(pact)` and `pact == started`;
  - `failedStartFreesTheHandle`: the second half, unchanged.

**`Tests/CompileFailures/AddAfterStart.swift`, `AddOnRunningServer.swift`:** add `@PactCoreActor` to the function.

### 2. `test: Cover the Pact core executor`

#### `Tests/PactFFITests/CoreExecutorTests.swift` (new)

Imports: `@testable import PactFFI`, `Foundation`, `Testing`.

Helpers at file scope:
- `@PactCoreActor private func queueQoS() -> UInt32 { qos_class_self().rawValue }`;
- `@PactCoreActor private func startPing() throws -> RunningServer`, which runs handle, add, start.

| Test | What it does | What it proves |
|---|---|---|
| `coreQueueQoSFloor` | `await Task(priority: .background) { await queueQoS() }.value` | `>= QOS_CLASS_USER_INITIATED.rawValue`: a low-priority caller still reaches the core queue at user-initiated QoS. It checks the queue, not the core's threads. |
| `coreWorkersRunAtUserInitiatedOrHigher` | `let server = try await startPing()`; `await server.shutdown()`; then `FFIProbe.coreWorkerQoS()` | The list is not empty, and every value is `>= QOS_CLASS_USER_INITIATED.rawValue` (M2). It does not depend on test order: after F1 the runtime is always built on the queue, whichever test does it first. |
| `deinitFallbackFreesServerAndHandle` | Not isolated. `let server = try await startPing()`. Record `port`, `pact`, and `before = await RunningServer.fallbackCleanupCount(port:)`. Then `_ = consume server`. | `fallbackCleanupCount == before + 1`, `!isRegistered(port:)`, `!FFIProbe.handleExists(pact)`. This is deterministic through FIFO, which the spike verifies. |
| `shutdownWaitsForTheCore` | Not isolated. Start a server. Then `let (marks, mark) = AsyncStream<Void>.makeStream()`, `PactCoreActor.queue.async { Thread.sleep(forTimeInterval: 0.3); mark.yield() }`, `await server.shutdown()`, `mark.finish()`. | Exactly one mark was collected: `shutdown()` waited for its job, which was queued behind the marker. A fire-and-forget `shutdown` would return before the mark. The pass direction has no timing dependence. |

#### `Tests/PactSwiftTests/Pact/CoreExecutorRunTests.swift` (new)

Imports: `Foundation`, `PactFFI`, `PactSwift`, `Testing`.

`everyRunEndingRemovesTheServer` takes `@Test(arguments: RunEnding.allCases)`, with `private enum RunEnding: CaseIterable, Sendable { case passes, bodyThrows, verificationFails, writeFails }`.

**Setup:**
- The test uses `getUser` in a temporary directory.
- The body records `server.port` into a captured local `var port: UInt16?`.
- The body also records `var before = await RunningServer.fallbackCleanupCount(port: server.port)`, read while the server is alive.

**The four endings:**

| Ending | What the body does |
|---|---|
| `passes` | sends `GET /users/1` |
| `bodyThrows` | throws `URLError(.badURL)` |
| `verificationFails` | sends nothing |
| `writeFails` | sends the request, while `directory` is a regular file, as in `RunTests.directoryIsARegularFile` |

The failing endings go through `thrownPactError`.

**What it proves:** right after `run`, two things hold for every ending:
- `!isRegistered(port:)`;
- `fallbackCleanupCount(port:) == before`.

The second check holds only if `run` awaited `shutdown()`. If it had dropped the server instead, the fallback Task would have run before the probe (FIFO) and incremented the count (M1).

#### `Tests/CompileFailures/CoreCallOffTheExecutor.swift` (new)

```swift
// expect-error: global actor 'PactCoreActor'-isolated
import PactFFI

func writeOffTheExecutor() throws {
  try RunningServer.writePact(port: 1, to: "/tmp", overwrite: true)
}
```

If the diagnostic's wording differs, use a stable fragment that names `PactCoreActor`, and record it.

### 3. `test: Check that a timed-out run leaves no server in the core` (F3)

Changes to `Tests/PactSwiftTests/Deprecated/CompletionRunTests.swift`:
- Add `import PactFFI`.
- Give `getInBackground` a parameter `timeout: TimeInterval? = nil`, before `then:`. When it is set, use an ephemeral configuration with `timeoutIntervalForRequest` and `timeoutIntervalForResource` both set to it. Existing callers do not change.
- In `missingDoneTimesOut`, replace everything from `// The mock server was shut down…` to the end of the closure:

```swift
      // The deterministic check: the core stopped the mock server and forgot it before run threw. The core closes
      // the port asynchronously, so the request below may still connect. It asks for a path no interaction serves:
      // it shows only that a late request neither hangs the test nor gets a 200, not whether the server answered.
      let urls = await recorded.collected()
      guard let baseURL = urls.first, let port = baseURL.port.flatMap({ UInt16(exactly: $0) }) else {
        Issue.record("the test function was not called with a base URL that has a port")
        return
      }
      let registered = await RunningServer.isRegistered(port: port)
      #expect(!registered, "the core still knows the mock server after the run")

      let afterwards = Outbox<Int?>()
      getInBackground(baseURL.appending(path: "not-an-interaction"), timeout: 5) { afterwards.send($0) }
      var statuses = afterwards.stream.makeAsyncIterator()
      let status = await statuses.next() ?? nil
      #expect(status != 200, "a request after the run was answered with 200")
```

- The first half of the test stays word for word, including `elapsed < .seconds(5)`. So does `cancellationEndsTheWait`.
- **PR text (S4).** F3 removes a race, and the coincidence of a 60 s probe inside a 60 s limit. It would not have failed before F1, so it is not a regression test for F1.

### 4. `docs: Say what stopping the mock server guarantees` (F2)

**`Pact+Completion.swift`:**
- In the first bullet, delete " The mock server is shut down;" and end the sentence with ";".
- After the bullet "everything else as in `run`.", add a paragraph that is sentence S.

**`MockServer.swift`:** the doc comment becomes "The mock server of one `Pact.run`." followed by sentence S.

**`Tests/MIGRATION-MAP.md`:**
- In the PR 10 table, "; the mock server is shut down" becomes "; the mock server is stopped and removed from the Pact core".
- Append at the end of the file:
  ```markdown
  ## Pact core executor (fix)

  Calls that start, query, write or stop mock servers run on one serial executor (`PactCoreActor`, user-initiated QoS), never on the caller's thread or Swift's cooperative pool. `Pact.run` stops the mock server and removes it from the Pact core on every path before it returns or throws; the core closes the port asynchronously.

  New tests, with no 1.x test: `PactFFITests/CoreExecutorTests` (4), `Pact/CoreExecutorRunTests` (1, with 4 arguments), and the compile-failure fixture `CoreCallOffTheExecutor`. `MockServerTests.freesServerAndHandleOnDeinit` is split into `shutdownFreesServerAndHandle` and `failedStartFreesTheHandle`. `CompletionRunTests.missingDoneTimesOut` now checks that the core no longer knows the server, and that a late request neither hangs nor gets a 200.
  ```

**`CHANGELOG.md`:** after "Built on Pact core 0.5.13.", add: "Calls that start, query, write or stop mock servers run on one serial executor at user-initiated QoS, so many parallel `Pact.run`s do not hold up Swift's cooperative thread pool. A run's mock server is stopped and removed from the Pact core before `run` returns or throws."

### 5. `test: Report which side stalled when a core round trip fails` (F4)

**In `coreExchange`:**
```swift
  let clock = ContinuousClock()
  let start = clock.now
  let reply: CoreReply
  do {
    reply = try await corePost(port: server.port, body: body)
  } catch {
    let elapsed = clock.now - start
    let matched = await server.allRequestsMatched
    let kinds = (try? await server.mismatches())?.map { String(describing: $0.kind) }
    throw CoreRequestFailed(port: server.port, elapsed: elapsed, allRequestsMatched: matched, mismatchKinds: kinds, underlying: error)
  }
```

**The error type:**
```swift
/// A round-trip request that failed, with what the core saw of it.
private struct CoreRequestFailed: Error, CustomStringConvertible {
  var port: UInt16
  var elapsed: Duration
  var allRequestsMatched: Bool
  /// nil when the mismatches could not be read.
  var mismatchKinds: [String]?
  var underlying: any Error
  var description: String {
    let seen: String
    if allRequestsMatched {
      seen = "handled and matched the request, so the stall came after its response"
    } else if let kinds = mismatchKinds {
      seen = kinds.allSatisfy { $0 == "missingRequest" }
        ? "not seen the request (only missing-request), so it stalled before the core's handler: accept or scheduling"
        : "seen the request (\(kinds)), so it stalled after the core's handler"
    } else {
      seen = "no readable mismatches (the mismatch read failed), so which side stalled is unknown"
    }
    return "POST /round-trip to 127.0.0.1:\(port) failed after \(elapsed): \(underlying). The core had \(seen)"
  }
}
```

`timeoutInterval = 30` stays. `coreServe` still shuts the server down before it rethrows.

## Diagnostics: kept versus experiments

**Kept permanently:**
- F4;
- `coreQueueQoSFloor`;
- `coreWorkersRunAtUserInitiatedOrHigher`;
- the fallback counter;
- the preconditions in `release` and `cleanUp`;
- the compile-failure fixture.

None of these costs anything on a green run.

**Not kept: `TEST_RUNNER_PACT_LOG_LEVEL=debug`.**
- Debug logs every connection and request for about 1,000 servers per run.
- It adds work on the tokio threads under test.
- The shutdown lines are at trace level anyway.
- #26 and #27 also change `build.yml`.

**Experiments.** Run them only if a verification run is red, each on `experiment/core-executor-e<n>` through `workflow_dispatch`, and only with nmcc24's approval at the time. Never merge them, and delete the branches afterwards with nmcc24's approval.

| # | Change | Decides |
|---|---|---|
| E1 | `env: TEST_RUNNER_PACT_LOG_LEVEL: trace` on the simulator step. Check that `xcrun xcresulttool get log --type console --path <bundle>` shows core lines. This needs #27's bundle upload. | Per port: accepted, handled, listener closed. EMFILE points to H3. |
| E2 | The RCA's spindump/`top` loop next to `xcodebuild test`, with the files uploaded | Worker QoS and state, or whole-machine starvation (H4) |
| E4 | `-skip-testing:PactSwiftTests/ParallelRunTests` (experiment only) | Whether contention is still the trigger |
| E5 | Print `getrlimit(RLIMIT_NOFILE)` and the number of entries in `/dev/fd` during `ParallelRunTests` | H3 |
| E6 | `xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b; sleep 60` before testing | Post-boot load (H4) |

## Verification plan

1. **Spike.** It passes on nmcc24's Mac on both platforms, with stops S-g, S-h, S-i, S-k and S-l clear.
2. **Every commit.** Each commit is green on the PR when pushed: one push per commit, all jobs green, 0 warnings.
3. **Hosted CI on the final head SHA.**
   - It needs three consecutive fully green runs of `Build`: the PR's own run, then two reruns, each started after the previous one finished, with `gh api -X POST repos/nmcc24/PactSwift/actions/runs/<run_id>/rerun`.
   - A run counts only if the simulator step ran and passed.
   - Any red run is a stop. Do not rerun to collect greens.
4. **Required A/B on nmcc24's Mac under a saturated CPU.**
   - **Why.** The RCA's hosted base rate is about 3 failing runs in 11 (p ≈ 0.27). At that rate, three greens happen by chance about 39 % of the time. The A/B adds statistical power.
   - **Design.** Main-base runs alternate with branch runs, to cancel drift.
     - Run 10 times on `main`, the base SHA of the final rebase.
     - Run 15 times on the final head SHA.
   - **Decision rule:**
     - The baseline counts only if `main` fails at least 2 of its 10 runs. That gives p̂ ≥ 0.2, and at that rate 15 straight greens happen by chance with probability (1 − 0.2)^15 ≈ 3.5 %.
     - The branch must then pass all 15.
     - **Inconclusive baseline.** If `main` fails 0 or 1 of 10, redo the whole A/B with `2 × hw.ncpu` hogs. If the baseline is still under 2/10, report "A/B inconclusive". nmcc24 then decides (Q7).
     - **Branch failure.** Any branch failure is a stop.
   - **Commands** for the Mac session:
     ```bash
     cd <the PactSwift clone> && git fetch origin
     git worktree add --detach ../ab-main <main SHA>
     git worktree add --detach ../ab-fix <final head SHA>
     UDID="$(Scripts/ci-simulator 'iOS 27.2')"; xcrun simctl boot "$UDID" || true
     OUT="$PWD/../ab-results"; mkdir -p "$OUT"
     for side in main fix; do
       (cd "../ab-$side" && xcodebuild build-for-testing -scheme PactSwift -destination "id=$UDID" \
         -derivedDataPath .dd SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet)
     done
     hogs="$(sysctl -n hw.ncpu)"          # second attempt: $((2 * $(sysctl -n hw.ncpu)))
     for _ in $(seq "$hogs"); do yes >/dev/null & done
     trap 'kill $(jobs -p) 2>/dev/null' EXIT
     for i in $(seq 1 15); do
       for side in main fix; do
         if [ "$side" = main ] && [ "$i" -gt 10 ]; then continue; fi
         bundle="$OUT/$side-$i.xcresult"; rm -rf "$bundle"; start=$(date +%s)
         status=0
         (cd "../ab-$side" && xcodebuild test-without-building -scheme PactSwift -destination "id=$UDID" \
           -derivedDataPath .dd -resultBundlePath "$bundle" -quiet) || status=$?
         echo "$side $i status=$status seconds=$(( $(date +%s) - start ))" | tee -a "$OUT/results.txt"
       done
     done
     ```
   - **Report:**
     - `results.txt`;
     - for each failed run, the failing tests from `xcrun xcresulttool get test-results summary --path <bundle> --format json`, including the F4 text;
     - the hog count and the Mac model and core count.
   - **Afterwards:** `git worktree remove --force` both worktrees.
5. **PR body evidence.**
   - For each of the three hosted runs: run id, simulator step duration, passed count, and the `ParallelRunTests` duration from the macOS `swift test` log.
   - The same figures for the last green `main` run.
   - The A/B table.

## Acceptance criteria

**AC1.** Every job is green with 0 warnings on every commit: `lint`, `large_files`, `release_asset`, `apple` and `CI passed`. The final head has its three consecutive hosted greens and a passing A/B.

**AC2.** Each call to a lock-taking function listed in D2 sits in one of these places:
- a `@PactCoreActor` function;
- `RunningServer.cleanUp`;
- `PactHandle.release`, which is called from `deinit`, `init`'s failure path and `cleanUp`, and checked at runtime by its precondition.

The PR body lists `git grep -n 'pactffi_' -- Sources/PactFFI` and marks each line against D2. `pactffi_generate_regex_value` and `pactffi_get_tls_ca_certificate` are in `mod.rs` but take no lock, and stay on the caller's thread.

**AC3.** `git diff origin/main -U0 -- Sources/PactSwift | grep -E '^[-+][^/]*\b(public|open)\b'` prints nothing.

**AC4.** `Pact.run` has a single exit through `Result`, and `await server.shutdown()` comes before it. `everyRunEndingRemovesTheServer` passes for all four arguments, with the fallback count unchanged. Under S-j, the count check is dropped and AC4 reads "the server is gone when `run` returns; the every-path property rests on the single exit and review".

**AC5.** Each of these checks prints nothing:
- `grep -rnE 'nonisolated\(unsafe\)|assumeIsolated|\.sync[ ({]|DispatchSemaphore|NSLock|os_unfair_lock|@unchecked' Sources Tests`;
- `git grep -nE '@PactCoreActor.*\basync\b' -- Sources` (this check is S1);
- `sed -n '/final class PactFileRegistry/,$p' Sources/PactSwift/PactFileWriter.swift | grep -nE '\b(async|await)\b'`;
- `grep -rnw 'Any' Sources Tests/PactSwiftTests Tests/PactFFITests` (nothing new).

In addition:
- `Scripts/check-unsafe` passes.
- `Thread.sleep` appears only in `CoreExecutorTests.shutdownWaitsForTheCore`.

**AC6.** No existing assertion or bound changes. The existing-test diff contains only:
- `@PactCoreActor` and `await` insertions;
- the split of `freesServerAndHandleOnDeinit`;
- the second half of `missingDoneTimesOut`, plus its `getInBackground` parameter and `import PactFFI`;
- `seedPact`'s body, where `shutdown()` replaces the keep-alive;
- the restructure of `CoreRoundTrip.coreServe` and `coreExchange`, and F4;
- the comment in `ParallelRunTests`;
- the `@PactCoreActor` attribute in the two compile-failure fixtures.

**AC7.** `Scripts/check-compile-failures` prints `ok` for all three fixtures.

**AC8.**
- Sentence S appears word for word in the `run` DocC, in `Pact+Completion.swift` and in `MockServer.swift`.
- The phrase "stopped and removed from the Pact core" appears in all three of those and in the migration-map cell.
- None of them says the port is closed when `run` returns.
- The CHANGELOG bullet reads as given in commit 4.
- The migration map changes only by the one cell and the appended section.

**AC9.** The PR body:
- follows the template, with the exact footer;
- lists the spike results, the fallbacks used, the probe values from the spike baseline and from after the change, the hosted-run table, the A/B table and the AC2 listing;
- says in Items of Note that F3 is not a regression test for F1.

## Tests: full list

**New:**
- **`PactFFITests` (`CoreExecutorTests`):** `coreQueueQoSFloor`, `coreWorkersRunAtUserInitiatedOrHigher`, `deinitFallbackFreesServerAndHandle`, `shutdownWaitsForTheCore`.
- **`PactSwiftTests` (`CoreExecutorRunTests`):** `everyRunEndingRemovesTheServer`, run once for each of its 4 arguments.
- **Compile-failure fixture:** `CoreCallOffTheExecutor`.

**Changed behaviour:**
- `CompletionRunTests.missingDoneTimesOut` (commit 3).
- `MockServerTests.freesServerAndHandleOnDeinit`, split into `shutdownFreesServerAndHandle` and `failedStartFreesTheHandle`.

**Changed mechanically:**
- `MockServerTests`: every test except `loggingBootstrapIsIdempotent`.
- `CStringTests`: all 5 tests.
- `PactFileWriterTests`: 3 calls to `seedPact`.
- `ParallelRunTests`: 1 call to `seedPact`, plus the comment.
- `Support/HTTP.swift`.
- `Support/CoreRoundTrip.swift`.
- The two compile-failure fixtures.

**Unchanged and load-bearing:**
- `ParallelRunTests`;
- `CompletionRunTests.cancellationEndsTheWait`;
- `RunTests.mainActorBody` and `RunTests.nonSendableCapture`;
- `CompletionRunTests.mainActorTestFunctionIsNotBlocked`;
- `XCTestRunTests`;
- `CoreRoundTripTests`.

**Count.** Six more Swift Testing functions than `main`: 4 in `CoreExecutorTests`, 1 in `CoreExecutorRunTests` with 4 cases, and 1 more from the split.

**Dropped since Revision 1 (M3):**
- `deinitDoesNotWaitForTheCore`. The `.sync` grep in AC5 and the shape of D3 pin what it checked.
- `coreBusyDoesNotStallTheCooperativePool`. The preconditions in `release` and `cleanUp`, together with compile-time isolation, pin what it checked.

## Merge order (M5)

**If #26 merges first:**
- Rebase this branch.
- In `Golden.swift`, make `readExamples(of:in:golden:)` (`:363`) `async throws`, and change its body to `try await RunningServer.writePact(…)`.
- Change both callers, at `:398` and `:425` (inside `run` bodies), to `try await readExamples(…)`.
- Put these three edits in commit 1, so that it builds on the new base. Force-pushing needs nmcc24's approval at the time.

**If this PR merges first:** #26 makes the same three edits. Tell the coordinator.

**Other overlap:**
- #26's `build.yml` and `Support/RoundTrip.swift` changes do not conflict with this PR.
- Both PRs append to the migration map. Whichever merges second keeps both sections, with its own section last.
- #27 changes only `build.yml`, so there is no conflict. It merges first (Q1).

## Stop conditions

For each stop, report to the coordinator with the CI or Mac output, and do not work around it.

- Spike stops S-g, S-h, S-i, S-k or S-l, or a spike failure that no listed fallback fixes.
- `coreQueueQoSFloor` or `coreWorkersRunAtUserInitiatedOrHigher` fails on either platform.
- A compile error that would need any of these:
  - a forbidden construct;
  - a public signature change;
  - an `async` function isolated to `PactCoreActor` in `Sources`;
  - an `await` inside `PactFileRegistry.write`.
- A `dispatchPrecondition` traps in any test.
- Any existing test fails in a way this brief does not predict, or would need its assertion or bound changed.
- A red run in the hosted verification. Report:
  - the failing test and its message, including the F4 text;
  - the run id;
  - whether #27's bundle is there;
  - which experiment you propose.
- The A/B fails, or is inconclusive.
- A rebase that needs a force-push: ask nmcc24 first.

## Risks

**The fallback in `deinit` stays reachable** from code at the `PactFFI` level. It is safe, queued and does not block. Each time it runs, it grows `fallbackCleanups` by one entry per port. Only tests that drop servers grow it, by fewer than 100 entries per run.

**Ephemeral port reuse.**
- `isRegistered(port:)` right after a run, and the `fallbackCleanupCount` check, could see another test's new server on the same port.
- That needs the OS to hand out the just-freed port within the window between shutdown and the probe, which is unlikely while the old listener is still bound.
- The count snapshot is taken while our server holds the port, so no other server can have used it before.
- Treat any such failure as a stop, not as a flake.

**H1 if the probe passes but CI stays red.** The workers run at the right QoS but are still starved (E2 shows it). Then the remaining lever is upstream.

**H3 (fd exhaustion)** is not addressed. E1 or E5 would show it.

**Throughput.** All core calls are now serial. `create` already held both locks, so the difference is negligible. The `ParallelRunTests` duration (evidence item 5) shows any regression.

**The A/B is not the hosted runner.** A saturated Mac stands in for a 3-vCPU VM straight after a fresh boot. That is why the baseline gate (main must fail at least 2 of 10) is part of the rule.

## Questions and decisions

1. **Merge #27 before this PR?** **Decided: yes.**
2. **How to verify the fix?** **Decided:** three consecutive hosted greens on the final SHA (the PR run plus two reruns), and the required Mac A/B as specified.
3. **Add a CHANGELOG bullet?** **Decided: yes**, with the narrowed wording in commit 4.
4. **Where does the spike run?** **Decided:** on nmcc24's Mac, from a local worktree. No GitHub branch for the spike. Experiment branches, if any, need nmcc24's approval at the time.
5. **Report upstream to pact-reference?** **Decided: not now.**
   - Revisit if spike stop S-l, or `coreWorkersRunAtUserInitiatedOrHigher`, shows that the workers do not inherit QoS.
   - The ask would then be a runtime-builder hook or a thread-QoS setting in pact_ffi.
6. **Should `PactCoreActor` be public?** **Decided: no, `package`.**
7. **Open: what if the Mac baseline does not reproduce?** This happens when `main` fails fewer than 2 of 10 runs, even with twice as many hogs as cores.
   - **Recommendation:** replace the A/B with 5 consecutive hosted greens on the final SHA, instead of 3. At p ≈ 0.27, 5 greens happen by chance 0.73^5 ≈ 21 % of the time.
   - Also record the hosted pass rate over the following week of `main` runs.

The PR branch can start once the spike has passed. Q7 matters only if the A/B turns out inconclusive.

## Follow-up (separate, not in this PR): the error-slot comment in `FFIError`

**The finding.** `pactffi_get_error_message` reads `LAST_ERROR` through `get_error_msg`, which calls `take()`. So the read **clears** the slot, and the comment in `Sources/PactFFI/FFIError.swift` ("The core never clears it") is wrong.

**What follows from it:**
- On the `-2` (buffer too small) retry path, the message has already been taken, so a message over 1024 bytes is lost.
- `newCoreMessage(since:)` suppresses a new message that is identical to the snapshot.

**Proposed follow-up PR:** `fix: Read the Pact core's last error once`.
- Size the buffer from the first read, or read with a large buffer once.
- Treat any non-nil read after the call as new, because the snapshot read already cleared the slot.
- Correct the comment.
- Add a `PactFFITests` case that fails today, for example a provider-state parameter error whose message is over 1024 bytes.

This does not block the executor fix. It is filed with nmcc24 through the coordinator.
