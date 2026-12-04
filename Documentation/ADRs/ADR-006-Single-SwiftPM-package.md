Status: accepted for 2.0. Supersedes ADR-004 and ADR-005.

# Context

PactSwift 1.x was an Xcode project with a SwiftPM manifest next to it. It depended on the separate `PactSwiftServer` package, which held the mock server as an XCFramework for Apple platforms and as source for Linux. It supported Carthage and Objective-C, and it shipped one product, `PactSwift`, which also contained provider verification (`git show v1-final:Package.swift`).

PactSwift 2.0 targets Swift 6 and Apple platforms on arm64. It uses one Pact core, which it pins and builds itself, so a release of PactSwift names the exact core it runs.

# Decision

- PactSwift is one SwiftPM package. There is no Xcode project and no other build system.
- The Pact core is the binary target `CPactFFI`. It is a zip attached to an immutable GitHub release of this repository, named `pact-ffi-<version>-<revision>`, and its checksum is in `Package.swift`. `.github/workflows/build_libpact_ffi.yml` builds it from a pinned `pact-reference` commit with `Scripts/build-pact-ffi`. A rebuild gets a new tag, so the checksum of a tag never changes.
- `PactFFI` is an internal target that wraps the C API. Unsafe code stays in it (`Scripts/check-unsafe`).
- There are two library products: `PactSwift` for consumer tests and `PactSwiftVerifier` for provider verification. A client that only writes consumer pacts never builds the verifier.
- The package has no package dependencies. The platforms are iOS 17 and macOS 14, on arm64 only.
- `PACTSWIFT_FFI_PATH` lets maintainers build against a locally built core.

# Consequences

- Linux, tvOS, Carthage and Objective-C are not supported in 2.0.
- The package identity is `pactswift`, the last part of the repository URL, which is the same as upstream's. One dependency graph cannot hold both PactSwift 1.x and 2.0.
- The licences of the Rust crates inside the core are listed in `THIRD_PARTY_NOTICES`, which is regenerated whenever the core changes.
- `Package.swift` reads `PACTSWIFT_FFI_PATH` from the environment of whatever build resolves it, a client's build included. A client that sets it links a local core instead of the released one.
- A new core needs a new release tag, a new checksum in `Package.swift` and a new `THIRD_PARTY_NOTICES`, in one change.

Note (2026-12-04): `Package.swift` now honours `PACTSWIFT_FFI_PATH` only in a clone where `build/pact-ffi/build-info.txt` exists (written by `Scripts/build-pact-ffi`, and part of the workflow artifact), and only for `build/pact-ffi/PactFFI.xcframework.zip` or `build/pact-ffi/PactFFI.xcframework`. A build that resolves PactSwift by URL ignores the variable. This restricts the consequence about a client that sets it, above.
