<p align="center">
  <img src="Documentation/images/pact-swift.png" alt="PactSwift" width="200">
</p>

# PactSwift

> **Rewrite in progress.** `main` is PactSwift 2.0 (Swift 6, Xcode 27, iOS 17 / macOS 14, arm64 only) and has no usable API yet. For 1.x use upstream [`surpher/PactSwift`](https://github.com/surpher/PactSwift).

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

Every `Pact.run` merges its interactions into the pact file, `<consumer>-<provider>.json` in the directory you pass. Several test processes can write the same file at the same time: the Pact core locks the file for each write, so no process loses another's interactions. This matters even without parallel testing: `swift test` runs XCTest and Swift Testing in separate processes.

Because every run merges, an interaction that a test renames or removes stays in the file. To start a test run from an empty file, delete the pact directory **before** the run, outside the tests. A test cannot do it, because it cannot tell whether another process of the same run has already written.

Pick the directory from the test file's path, with `#filePath`. Here it is a `Pacts` folder next to the test file:

```swift
let pactDirectory = URL(filePath: #filePath)
  .deletingLastPathComponent()
  .appending(path: "Pacts", directoryHint: .isDirectory)
let pact = Pact(consumer: "my-app", provider: "users", writer: PactFileWriter(mode: .merge), directory: pactDirectory)
```

The examples below assume that folder is `Tests/MyAppTests/Pacts` in a Swift package, or `MyAppTests/Pacts` in an app project.

In CI, delete it in a step before the tests:

```yaml
- name: Delete the pact files of earlier runs
  run: rm -rf Tests/MyAppTests/Pacts
- name: Test
  run: swift test --parallel
```

In Xcode, delete it in a pre-action of the scheme's Test action: **Product › Scheme › Edit Scheme… › Test › Pre-actions › + › New Run Script Action**. Under **Provide build settings from**, pick the test target, so `SRCROOT` is set. In an app project, `SRCROOT` is the folder that holds the `.xcodeproj`:

```sh
rm -rf "${SRCROOT:?}/MyAppTests/Pacts" >"${TMPDIR:-/tmp}/pact-clean.log" 2>&1
```

`${SRCROOT:?}` stops the script when no build settings were picked, instead of deleting `/MyAppTests/Pacts`. A pre-action shows no output and its failure does not stop the tests, so the log is the place to look; check once that the folder is gone after a run.

In a Swift package, use the CI step, or a script you run before testing.

On the iOS simulator, a directory built from `#filePath` is the only kind that keeps the file: the simulator's temporary directory does not survive to the next test run, and with parallel testing not even to the end of the run. On a physical device, use the temporary directory, the only writable place, and copy the file off the device after the run.

Read or upload the pact files only after the test run has finished. During a write, the file can briefly be empty.

## Golden files

`Tests/Fixtures/golden-1x` was recorded from the `v1-final` tag with `Scripts/record-golden`. To re-record, check out that tag.

## License

See [LICENSE.md](LICENSE.md).
