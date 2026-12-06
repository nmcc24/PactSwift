# Releasing PactSwift

Releases are made with `Scripts/release`. It prepares the pull requests and the draft release, and it prints the commands that only the owner runs. It never creates or pushes a tag, never publishes a release and never force-pushes. `Scripts/release help` lists the subcommands; `Scripts/test-release` tests the script, and CI runs it.

A version looks like `2.0.0-beta.1` or `2.0.0`. Its tag is the version with a `v` in front.

## Prerequisites (owner)

- A tag ruleset on `refs/tags/v*` (deletion, update and non-fast-forward), like the one for `pact-ffi-*`. The script reads the repository's rulesets, and `draft` and `tag` warn when no active tag ruleset covers `refs/tags/v*`.
- Immutable releases enabled. `verify` checks that the published release is immutable.

## The six steps

| # | Who | Command | What happens |
|---|---|---|---|
| 1 | maintainer | `Scripts/release prepare <version>` | Opens a draft pull request that sets `PactSwiftVersion.current` and the changelog heading to `<version>`. Review and merge it. |
| 2 | maintainer | `Scripts/release check <version>` | Finds the merge commit, shows the state of CI and prints the checklist below. |
| 3 | maintainer | `Scripts/release draft <version> --sha <sha>` | Creates the draft release for the commit the checklist ran on. |
| 4 | owner | `Scripts/release tag <version>` | Prints the commands the owner runs: create the annotated tag, push it, then publish the draft. |
| 5 | maintainer | `Scripts/release verify <version>` | Checks the tag, the published release and, on the Mac, that SwiftPM resolves the version from a clean cache. |
| 6 | maintainer | `Scripts/release start-dev <version>` | Opens the draft pull request that puts `main` back on a `-dev` version. Review and merge it. |

`--dry-run` on `prepare`, `draft` and `start-dev` prints every write instead of running it. The commit is made on the local branch `dry-run/<branch>`.

Push the annotated tag before publishing the draft. If the tag is missing at publish time, GitHub creates a lightweight tag, and with immutable releases a published release and its tag cannot be changed afterwards. The printed publish command has `--verify-tag`, which makes `gh` refuse to publish without the tag.

## The merge freeze

No other pull request merges between the release pull request's merge and the `-dev` pull request's merge. The one exception is a fix that must be in the release: merge it, then run `check` again with `--sha` on the new commit. In that window `main` labels pact files with the released version. Nothing enforces the freeze; the maintainer running the release holds it.

## The checklist

`check` prints this for the release commit:

- Hosted CI is green on the merge commit.
- On the Mac, the full suite on macOS and on the iOS simulator, with no compiler warnings, and with Thread Performance Checker on and no report except the three known priority inversions in mock-server cleanup (see `Sources/PactFFI/CoreExecutor.swift`).
- The golden pact-diff (`Scripts/pact-diff`), with every difference explained.
- The multi-process test harness, if the repository has one.
- The sample app, which depends on the release commit by `revision`: one `Pact.run` on macOS and on the simulator, and a build for a device.
- One run of the full suite on an iOS 17 simulator runtime. Xcode 27.2 cannot download that runtime, so install it before the release, from a runtime image with `xcrun simctl runtime add` or with an older Xcode.
- Thread Sanitizer on `swift test` (`swift test --sanitize=thread`), with no report in PactSwift code except the known false positive on `PactCoreActor` (see "Thread Sanitizer" below); record the result, and every report, in the release pull request. The prebuilt Rust core is not instrumented, so Thread Sanitizer sees the Swift side and the interceptors only.
- `Scripts/broker-check` against the real Pact Broker, on macOS (the `--simulator` mode once, for the first beta). It uses basic auth, so token authentication is not exercised against a real broker.
- One provider verification over HTTPS, on macOS and on the iOS simulator, against an HTTPS pact source or broker that you choose at release time; with `PACT_LOG_LEVEL=debug`, check that the core fetched it.

For a final release, also:

- The 8-process x 2,000-run stress run.
- Date-format evidence at an instant on 29-31 December for the supported letters.
- The latest Pact core advisory check.
- No exception to the iOS 17 run or to the HTTPS provider verification on both macOS and the iOS simulator, above.
- `MIGRATION.md` and the changelog checked against the API listing.
- The soak agreed in the release policy has passed, with evidence.

For a final release, the release pull request must also update `SECURITY.md` (replace the beta sentence with the statement that the latest 2.x release is supported) and the README banner by hand. Amend those edits into the one release commit (`git commit --amend`) so the pull request stays a single commit; `check` warns when either file changed after the release commit it found.

## Thread Sanitizer

Thread Sanitizer sometimes reports a "Swift access race" between two jobs of `PactCoreActor`, the global actor whose executor is the serial dispatch queue `pactswift.pact-core`: in 8 of 39 runs of the suite (some with extra checks or some tests skipped) on the Mac with Xcode 27.2, in December 2026. It is a false positive: as far as we can tell, Thread Sanitizer records no order between the jobs that the Swift runtime runs on a `DispatchSerialQueue` executor. `Sources/PactFFI/CoreExecutor.swift` gives the evidence in brief. A run with such a report exits with status 1 although every test passed.

A report is this false positive only when all of these hold:

- both accesses are to the stored state of one of these, and to nothing else: `PactFileRegistry` (its `files` and `owners`, read and written by `check`, `write` and `checkOwner` in `Sources/PactSwift/PactFileWriter.swift`) or the tests' `CleanupWatch.pending` (written by the observer that `RunningServer.cleanUp` calls);
- frame #0 of each stack is one of those functions or that observer, all isolated to `PactCoreActor`, and each stack passes through `swift::runJobInEstablishedExecutorContext` with only `PactCoreActor`-isolated frames (and compiler-generated thunks) between frame #0 and it;
- both threads are described as "a GCD worker thread", and no mutex is listed at either access.

Record such a report in the release pull request as the known false positive, with the run's log. Treat any other report as a real race until shown otherwise, including a report on other `PactCoreActor` state. To show that such a report is the same false positive, put `dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))` and an overlap trap (a relaxed atomic counter that must be 1 inside the function) in the functions at frame #0 on a scratch branch. Run the full suite at least 10 times with Thread Sanitizer, until the report has come back at least once, and 5 times without: neither check may fire. Then add the state to the list above in the same pull request that records it. `PactFileRegistry` is listed although its instrumented runs did not reproduce the report: the mechanism is the same, the stacks have the same shape, and the `CleanupWatch` runs and a standalone reproduction show it.

The two exit tests (`noNegatedClassPatternAbortsTheProcess` and `coreAbortsOnANULPatternWithoutTheCheck`) are disabled when the Thread Sanitizer runtime is loaded. Under Thread Sanitizer the child process of an exit test aborts at startup ("Interceptors are not working"), even with an empty body, because the sanitizer runtime is not loaded into it early enough; `TSAN_OPTIONS` cannot change that. Setting `DYLD_INSERT_LIBRARIES` does not help either: macOS drops it when `swift` starts. The runs without Thread Sanitizer cover both tests.

## Recovery

- **A draft release created by mistake:** delete it in the GitHub UI and run `draft` again. The script never deletes anything.
- **A failed pull request creation:** run the same subcommand again. If the branch is already pushed with exactly the commit the script would write, it only opens the pull request. If the branch exists with other content, or a pull request from it is already open, the script says so and stops.
- **A tag pushed at the wrong commit before publishing:** the owner deletes the tag, if the ruleset allows a bypass, or uses the next version number. After publishing nothing can be changed.

## Changelog conventions

- Line 1 of `CHANGELOG.md` is the unreleased heading `# <base> (unreleased)`, for example `# 2.0.0 (unreleased)`.
- `prepare` renames it to `# <version>`, without a date: the tag and the release carry the date. A prerelease needs at least one `* ` line in the section.
- `start-dev` inserts a new `# <base> (unreleased)` heading above the released section.
- The release notes are read from `CHANGELOG.md` at the release commit. A final release's notes are the final section followed by every `-beta.N` and `-rc.N` section of the same base, newest first, each under its own `## <version>` heading, so the notes list every change since the previous major version. The changelog keeps the sections separate.
- A final release with an empty section gets one bullet: `* No changes since <previous tag>; the changes since the previous release are in the <base> prerelease sections below.`
- A released section is never edited after its tag. Its text is what the published release notes say, and a final release's notes are built from these sections, so an edit would make the history disagree with the releases. A fix goes into the unreleased section as `Fixed since <version>: …`; a wrong statement in a released section is corrected the same way. `Scripts/check-docs` checks that every `Breaking:` bullet of a 2.x section, released ones included, cites an existing `MIGRATION.md` heading, so keep the headings that a released section cites.
