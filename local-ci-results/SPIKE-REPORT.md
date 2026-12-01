# Core-executor spike: results (brief 135a388, "Step 0")

Worktree on origin/main e543976. Xcode 27.2 (27B52), Apple Swift 6.4.2 (swiftlang-6.4.2.1.9).
Simulator: iPhone Duo, iOS 27.1. `Scripts/ci-simulator 'iOS 27.2'` found no iOS 27.2 runtime on this Mac
(18 attempts), so the simulator runs used 27.1.

## Build

| Attempt | Result | Diagnostic | Change |
|---|---|---|---|
| 1 | failed | `FFIProbe.swift: cannot find type 'thread_act_array_t'` (and the other Mach names) | added `internal import Darwin`, as the brief allows |
| 2 | failed | `CoreExecutor.swift:21:5: expression uses unsafe constructs but is not marked with 'unsafe'` | fallback **S-f**: `unsafe Self.queue.asUnownedSerialExecutor()` |
| 3 | succeeded | 0 warnings, 0 errors | |

`Scripts/check-unsafe`: exit 0, "No unsafe code outside Sources/PactFFI."

## Spike tests

| Test | macOS | iOS 27.1 simulator |
|---|---|---|
| crossesFromANonisolatedTask | pass | pass |
| crossesFromTheMainActor | pass | pass |
| isolatedSyncTest (`@PactCoreActor @Test`) | pass | pass |
| isolatedClosureInheritsTheActor | pass | pass |
| droppedOffTheActorRunsTheFallbackFirst (FIFO) | pass | pass |
| queueBlockRunsBeforeALaterActorJob (FIFO, 100 rounds) | pass | pass |
| isolatedTaskRunsBeforeALaterActorJob (FIFO, 100 rounds) | pass | pass |
| queueQoSFloor | pass | pass |
| isolatedClassSingleton | pass | pass |
| workersAfterAFirstCallOnTheActor | **fail** | **fail** |
| workersAfterAFirstCallFromABackgroundTask | fail as written; pass with the name fix | pass (name fix) |

No `dispatchPrecondition` trapped (S-g not hit), and no forbidden construct was needed (S-i not hit).
Fallbacks S-a, S-b, S-c, S-d, S-e, S-j and S-k were not needed.

## Worker QoS probe

**As written, the probe finds no workers on macOS:** `SPIKE workers after a first call on the actor: []` and
`SPIKE workers after a first call from a background task: []`. The cause is the thread name: the core's tokio worker
threads are named `tokio-rt-worker`, not `tokio-runtime-worker`. A diagnostic listing every thread's name and QoS,
`logs/thread-names-diagnostic.txt`, shows 10 `tokio-rt-worker` threads at 0x15.

With only the name string corrected, everything else unchanged:

| Line | macOS (3 runs each) | iOS 27.1 simulator |
|---|---|---|
| SPIKE workers after a first call on the actor | `[15 ×10]` every run | `[15 ×10]` |
| SPIKE workers after a first call from a background task | `[15 ×10]` every run | `[15 ×10]` |

0x15 is QOS_CLASS_DEFAULT. The workers neither inherit the actor queue's user-initiated QoS (0x19) nor a background
caller's QoS (0x09). They run at default QoS whatever thread builds the runtime.

**Stop condition S-l applies:** `workersAfterAFirstCallOnTheActor` finds workers below 0x19. Per the brief, F1 fixes
H2 (cooperative-pool blocking) but not H1 (worker QoS), and nmcc24 decides between going ahead for H2 alone and
filing the upstream issue (Q5). I stopped there: nothing beyond Step 0 was done.

## Files

- `spike-files/`: the spike sources as built. `CoreExecutor.swift` is the brief's code plus S-f. `FFIProbe.swift` is
  the brief's probe plus `import Darwin`, the name fix, and a labelled diagnostic-only extension.
  `CoreExecutorSpikeTests.swift` is exactly the brief's code. `CoreExecutorSpikeDiag.swift` is the diagnostic test.
  `FFIProbe.swift.diff` is the diff against main.
- `logs/`: every build log, every `swift test` and `xcodebuild test` log (ANSI stripped, local paths shortened),
  the check-unsafe output, and the thread-name diagnostic.
