# PR #28 hosted run 2: the full spindump, every process

Source: the attachment `2026-12-01 211205 +0000-Spindump_0_97F0D52C-E21D-4BAD-BEC4-EDF928C86177.txt` in the
`simulator-tests-xcresult` artifact of run 46732218788, attempt 4, job 142992117471.
- **Requested by:** testmanagerd [4459], "XCTest Diagnostics", when lateDoneIsIgnored exceeded its time allowance.
- **Window:** 21:12:05.78 to 21:12:10.76 UTC, 297 samples at 10 ms, 828 processes.
- **Saved as:** `pr28-run2-full-spindump.txt.gz` (11,743,555 bytes, gzipped to 1.25 MB).
- **See also:** `pr28-run2-xctest-spindump.txt` holds the test process's section alone, and `pr28-run2-lateDone.md`
  holds the timeline.

## Short version: the test process was blocked writing its console output

The test process spent most of this window **blocked in `write()` on its stdout**. Its stdout is a character device
(`spec_write` in the kernel, so a pty or tty), and xcodebuild reads it.

Every Swift Testing event goes through XCTest's `ConsoleOutputEventHandler`, which writes to that stdout on the
thread that posted the event. When the write blocks, so does the test's own thread:
- 362 thread-samples of the test process were in `write()`/`__write_nocancel` inside
  `ConsoleOutputEventHandler.handleEvent`, plus 18 waiting for the event recorder's lock behind them.
- Those samples were spread over 6 threads, all on Swift's cooperative pool, which is 3 threads wide on this 3-CPU
  VM. The process notes say "Workqueue exceeded cooperative thread limit for 33 samples".
- One thread sat in a single `write()` for 189 consecutive samples (1.9 s), in `_XCTestInsertOutputBarrier`, kernel
  `spec_write` -> `lck_mtx_sleep`.

On the reading side, **xcodebuild drained the pty slowly**:
- **The reader thread waits for the main thread.** xcodebuild's `NSFileHandle.fd_monitoring` thread
  (`IDEConsoleAdaptor _getOutputFromFileHandle:`) was blocked in `DVTSyncPerformBlock` -> `semaphore_wait` for 282 of
  297 samples. It reads one chunk, then waits synchronously for the main thread to process it, and only then reads
  again.
- **The main thread processes console output slowly.** It runs at utility QoS with coalesced timers (tier 3), and it
  did the console processing:
  - `XCTHWrappedLaunchSession.parseConsoleOutput` -> `XCTHTestOutputProcessor outputResultForRawOutput:` ->
    `stringByReplacingOccurrencesOfString`;
  - plus `_enqueueConsoleChunk` and malloc-heavy work.

  It was often runnable rather than running, and once blocked by a turnstile.
- **xcodebuild's other busy threads were writing files.** The result-bundle thread was in
  `FileSystem.writeFileContents` / `fclose` -> `_swrite` for all 297 samples, and the session log thread
  (`XCTHTestSessionLog.on_queue_writeLogData` -> `fileWrite`, `apfs_vnop_write`) for 91. On this VM disk writes were
  slow, and they compete with console processing in the same process.

So each Swift Testing event cost a pty write that waited on xcodebuild. With a 3-wide cooperative pool, a few blocked
writers stall every Swift task in the process. That fits the run's symptoms: pure tests taking 6 to 18 s, every test
around a minute, and event delivery to xcodebuild lagging about a minute.

The volume was small: the test output the bundle kept is 121 KB, 1,395 lines over about 100 s. The bottleneck is
xcodebuild's consumer throughput on this VM, not how much the tests print. The counting doesn't include any os_log
mirroring ("Console logging policy: Mirror os_logs to std:err").

## Each process

**xcodebuild [3149]** (parent bash; 0.082 s CPU, 9 threads, 5 idle work-queue threads omitted)
- Main thread (main queue + `com.apple.dt.Xcode.IDETesting.consoleProcessing`, utility QoS):
  - 145 samples in the run loop;
  - about 45 in malloc;
  - 42 in `parseConsoleOutput` / `outputResultForRawOutput:` / `stringByReplacingOccurrencesOfString`;
  - 24 in `_enqueueConsoleChunk`;
  - 17 in `_timerFiredForTargetOutputWaitingForNewline:`;
  - 8 in `_getData:fileHandle:overflowBuffer:stringBuffer:`;
  - 4 in `_XCT_testCaseWithIdentifier:didFinishWithStatus:duration:`.
- `com.apple.NSFileHandle.fd_monitoring` (the reader of the test process's stdout): 282 samples blocked in
  `DVTSyncPerformBlock` waiting for the main thread, 15 in `availableData` -> `read`.
- `com.apple.dt.XCTest.ResultBundle`: 297 samples writing files (`writeFileContents`, `fclose` -> `_swrite`,
  `apfs_vnop_inactive`).
- `com.apple.dt.XCTHTestSessionLog`: 91 samples, `CFWriteStreamWrite` -> `fileWrite` (78), `apfs_vnop_write` (10).
- `DTXChannel serializer queue`: 72 samples decoding NSKeyedArchiver messages from the test process.

**xctest [4597]** (the test process; 2.416 s CPU, 42 threads; details in `pr28-run2-xctest-spindump.txt`)
- **Blocked on the pty:** 362 thread-samples in pty writes within `ConsoleOutputEventHandler`, 18 waiting on its
  lock.
- **Core queue:** busy in about 158 samples, mostly twoHundredParallelRunsMerge's pact-file merge.
- **CFNetwork:** about 60 short `com.apple.CFNetwork.Connection` queues.
- **tokio:** three `tokio-rt-worker` threads, mostly idle.
- **Process notes:** cooperative thread limit exceeded for 33 samples, constrained thread limit for 174.

**testmanagerd [4459]** (host side, parent launchd; 3 threads) and **testmanagerd [4366]** (in the simulator, parent
launchd_sim; 2 threads): both idle. Their main threads are in the run loop; [4459]'s last ran 209 s earlier.
Neither is in the data path of the console output.

**diagnosticd [4384]** (in the simulator; 1.266 s CPU, 29 threads, 28 idle omitted)
- `com.apple.diagnosticd.stream` (77 samples): `_NSJSONWriter`, `dispatch_io_write`.
- `com.apple.libdispatch-io.streamq` (77 samples): `_dispatch_stream_handler`.
- Many overcommit threads in `_dispatch_sync_f_slow` / `__DISPATCH_WAIT_FOR_QUEUE__` (9 to 23 samples each, mostly
  samples 155 to 168).
- Peer queues for apsd [4398], xctest [4597] and pid 5304 (spotlightknowledged).
- Note: "Workqueue exceeded active constrained thread limit for 14 samples".
- So it was streaming log data out as JSON. It was busy, but no thread was blocked on a pipe or pty write.

**diagnosticd [4397]** (host side, parent launchd; 0.766 s CPU, 2 threads)
- `com.apple.diagnosticd.reflect-read-fd6` (54 samples, 0.594 s CPU): `_NSJSONReader parseData`, `newJSONString`.
  This is the host side reading the simulator's diagnosticd stream from fd 6.
- No blocked reads.

**launchd_sim [4321]** (0.009 s CPU, 6 threads): idle. `com.apple.xpc.launchd.eventq` 5 samples
(`xpc_pipe_routine_reply`), the signal thread idle.

**logd [4328]** (in the simulator; 0.030 s CPU, 6 threads)
- `com.apple.logd.store` 110 samples (`_dispatch_block_async_invoke2`, `compression_encode_buffer`).
- `com.apple.uuid.harvest` 297 samples: 146 in `xpc_connection_send_message_with_reply_sync`, 98 freeing xpc
  objects.
- `firehose.drain-mem` 123 and `firehose.drain-io` 27, freeing.
- Not blocked on the test process.

**logd [94]** (host; 0.007 s CPU): light `logd.store` and firehose drains. **logd_helper [4382]**: 249 samples in
xpc entitlement checks and connection events (0.004 s CPU).

**com.apple.CoreSimulator.CoreSimulatorService [1278]**, **CoreSimulatorBridge [4357]** and **SimulatorTrampoline
[1410]**: idle in their run loops. CoreSimulatorBridge's main thread last ran 174 s earlier.

**System:** 14.9 s of CPU in 4.98 s on 3 CPUs, so the host was saturated. The heaviest processes: spindump 6.04 s
(the spindump itself), xctest 2.42 s, kernel_task 2.18 s, diagnosticd 1.27 + 0.77 s, apsd 0.35 s, SpringBoard
0.21 s.

## Caveats

- The window starts 92 s into the Swift Testing run, after CompletionRunTests had finished. It shows the state at
  21:12:05, not what lateDone waited on at the start.
- A spindump shows no file descriptors. That the blocked writes target the test process's stdout rests on:
  - `spec_write`: a device write, not a file or pipe;
  - the caller: `ConsoleOutputEventHandler`, whose job is console output;
  - the launch policy: "read stdio from File Descriptors".
- Whether this also happens on the Mac at a smaller scale isn't measured. On the Mac, xcodebuild's main thread and
  the disk are much faster.
