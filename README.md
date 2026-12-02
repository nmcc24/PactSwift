<p align="center">
  <img src="Documentation/images/pact-swift.png" alt="PactSwift" width="200">
</p>

# PactSwift

> **Rewrite in progress.** `main` is PactSwift 2.0 (Swift 6, Xcode 27, iOS 17 / macOS 14, arm64 only) and has no released API yet. For 1.x use upstream [`surpher/PactSwift`](https://github.com/surpher/PactSwift).

## Provider verification

Provider verification is the `PactSwiftVerifier` product, separate from `PactSwift`, so an app that only writes consumer pacts never builds it. Add it to your provider test target and verify pacts from a Swift Testing (or XCTest) test:

```swift
import Foundation
import PactSwiftVerifier
import Testing

@Test func verifiesTheUsersProvider() async throws {
  let options = ProviderVerifier.Options(
    provider: .init(name: "Users API", url: URL(string: "http://127.0.0.1")!, port: 8080),
    pactsSource: .directories(["/path/to/pacts"])
  )
  // Throws a VerificationError, which fails the test, when the provider does not honour the pacts.
  try await ProviderVerifier().verify(options: options)
}
```

A run that verifies no interaction (an empty directory, a provider name that no pact has, a filter that selects nothing) fails too. `Provider(name:)` is the provider's name as written in the pacts, and a directory source requires it.

## Build

With Xcode 27.2 selected, run `swift test`. The package links the Pact core as a binary target. To build against a locally built core, set `PACTSWIFT_FFI_PATH` to a path relative to the package root:

```sh
Scripts/build-pact-ffi                      # or download the workflow artifact into build/pact-ffi
PACTSWIFT_FFI_PATH=build/pact-ffi/PactFFI.xcframework.zip swift test
```

`Scripts/build-pact-ffi` needs:

- a `pact-reference` checkout at the pinned commit (`PACT_FFI_COMMIT`), found through `PACT_REFERENCE_DIR` (default `pact-reference`);
- rustup with the pinned toolchain (`RUST_VERSION`) and the three targets `aarch64-apple-darwin`, `aarch64-apple-ios` and `aarch64-apple-ios-sim`.

It pins libc for iOS, checks the header's SHA-256, the exported symbol count and each slice's minimum OS, and writes the zip and its checksum to `build/pact-ffi`.

## Pact files and parallel test runs

Every `Pact.run` merges its interactions into the pact file, `<consumer>-<provider>.json` in the directory you pass. Several test processes can write the same file at the same time: the Pact core locks the file for each write, so no write is lost to a concurrent one. This matters even without parallel testing: `swift test` runs XCTest and Swift Testing in separate processes.

Give each interaction a description of its own. The checks for a reused description run within one process only. Across processes, the later write replaces an interaction with the same description and provider-state names, and an interaction without provider states replaces one with states and the same description, and nothing reports it. `swift test --parallel` runs every XCTest test in a process of its own, so there nothing detects a reuse between XCTest tests.

Because every run merges, an interaction that a test renames or removes stays in the file. To start a test run from an empty file, delete the pact directory **before** the run, outside the tests. A test cannot do it, because it cannot tell whether another process of the same run has already written.

Build the directory from the test file's path, with `#filePath`, so it is the same on every run and on the iOS simulator (see below). Here it is a `Pacts` folder next to the test file:

```swift
let pactDirectory = URL(filePath: #filePath)
  .deletingLastPathComponent()
  .appending(path: "Pacts", directoryHint: .isDirectory)
let pact = Pact(consumer: "my-app", provider: "users", writer: PactFileWriter(mode: .merge), directory: pactDirectory)
```

The examples below assume that folder is `Tests/MyAppTests/Pacts` in a Swift package, or `MyAppTests/Pacts` in an app project. Add it to `.gitignore`, or the file of an earlier run is committed, and deleting the folder shows up as a change.

In CI, delete it in a step before the tests:

```yaml
- name: Delete the pact files of earlier runs
  run: rm -rf Tests/MyAppTests/Pacts
- name: Test
  run: swift test --parallel
```

In Xcode, delete it in a pre-action of the scheme's Test action: **Product › Scheme › Edit Scheme… › Test › Pre-actions › + › New Run Script Action**. Under **Provide build settings from**, pick the test target, so `SRCROOT` is set. In an app project, `SRCROOT` is the folder that holds the `.xcodeproj`:

```sh
exec >"${TMPDIR:-/tmp}/pact-clean.log" 2>&1
date
rm -rf "${SRCROOT:?}/MyAppTests/Pacts"
echo "deleted ${SRCROOT}/MyAppTests/Pacts"
```

`${SRCROOT:?}` stops the script when no build settings were picked, instead of deleting `/MyAppTests/Pacts`. A pre-action shows no output and its failure does not stop the tests, so the log is the place to look: it ends with `deleted …` when the folder was deleted. Check once that the folder is gone after a run. A run from an `.xctestrun` file (`xcodebuild test-without-building -xctestrun`) runs no pre-action, so use the CI step there.

In a Swift package's scheme, `SRCROOT` is empty in a pre-action (and so are `PROJECT_DIR` and `SOURCE_ROOT`), but `WORKSPACE_PATH` is set, to `<package folder>/.swiftpm/xcode/package.xcworkspace`. The pre-action's working directory is the temporary directory, so build the path from `WORKSPACE_PATH`. Here the folder is `Tests/MyAppTests/Pacts` in the package:

```sh
exec >"${TMPDIR:-/tmp}/pact-clean.log" 2>&1
date
root="${WORKSPACE_PATH%/.swiftpm/xcode/package.xcworkspace}"
[ "$root" != "$WORKSPACE_PATH" ] || { echo "unexpected WORKSPACE_PATH: '$WORKSPACE_PATH'"; exit 1; }
rm -rf "${root:?}/Tests/MyAppTests/Pacts"
echo "deleted ${root}/Tests/MyAppTests/Pacts"
```

The check stops the script when `WORKSPACE_PATH` is empty or is not the package's own workspace (the package is open inside another workspace or project), instead of deleting somewhere else, or reporting a folder it did not delete; `${root:?}` is a second guard for the empty case.

On the iOS simulator, do not use the temporary directory: it does not survive to the next test run, and with parallel testing not even to the end of the run. A directory built from `#filePath` is a path on the Mac, and keeps the file. That needs the tests to run where they were built, with the source tree writable: a macOS test host with App Sandbox cannot write there (use its container's temporary directory, which survives on macOS), and a build on one machine that is tested on another has no such path. On a physical device, use a directory the app can write, such as the temporary directory, and copy the file off the device after the run.

Running one test from Xcode runs the pre-action and then writes only that test's interactions, so the file is complete only after a full run.

Read or upload the pact files only after the test run has finished. During a write, the file can briefly be empty. A run that is killed during a write can leave an empty file, from which the next write starts again, or a partial file, to which every later write fails with `PactError.pactFileWriteFailed` until the directory is deleted.

## Golden files

`Tests/Fixtures/golden-1x` was recorded from the `v1-final` tag with `Scripts/record-golden`. To re-record, check out that tag.

## License

See [LICENSE.md](LICENSE.md). The Pact core binary that PactSwift links is built from third-party Rust crates; [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) lists them with their licences.
