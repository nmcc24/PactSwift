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

## Golden files

`Tests/Fixtures/golden-1x` was recorded from the `v1-final` tag with `Scripts/record-golden`. To re-record, check out that tag.

## License

See [LICENSE.md](LICENSE.md). The Pact core binary that PactSwift links is built from third-party Rust crates; [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) lists them with their licences.
