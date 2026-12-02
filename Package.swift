// swift-tools-version:6.4
import PackageDescription

// The Pact core, built by .github/workflows/build_libpact_ffi.yml. A rebuild gets a new
// release tag (pact-ffi-<version>-<revision>), so the checksum of a tag never changes.
// Scripts/check-pact-ffi-release reads both lines: keep them literal.
let pactFFIURL = "https://github.com/nmcc24/PactSwift/releases/download/pact-ffi-0.5.13-1/PactFFI.xcframework.zip"
let pactFFIChecksum = "d479390521950e2637c68d4843737dfae528883ab738ac04fd5f81792b7c4527"

// Maintainers and CI only: PACTSWIFT_FFI_PATH is a path, relative to the package root, to a local
// PactFFI.xcframework.zip (or an unzipped PactFFI.xcframework), e.g. build/pact-ffi/PactFFI.xcframework.zip.
let cPactFFI: Target = if let path = Context.environment["PACTSWIFT_FFI_PATH"], !path.isEmpty {
  .binaryTarget(name: "CPactFFI", path: path)
} else {
  .binaryTarget(name: "CPactFFI", url: pactFFIURL, checksum: pactFFIChecksum)
}

let swiftSettings: [SwiftSetting] = [
  .treatAllWarnings(as: .error),          // dropped by SwiftPM when this is a remote dependency
  .strictMemorySafety(),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("ImmutableWeakCaptures"),
]

let package = Package(
  name: "PactSwift",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "PactSwift", targets: ["PactSwift"]),
    .library(name: "PactSwiftVerifier", targets: ["PactSwiftVerifier"]),
  ],
  targets: [
    cPactFFI,
    .target(
      name: "PactFFI",
      dependencies: ["CPactFFI"],
      swiftSettings: swiftSettings,
      linkerSettings: [
        .linkedFramework("SystemConfiguration"),
        .linkedFramework("Security"),
        .linkedFramework("IOKit", .when(platforms: [.macOS])),
        .linkedFramework("UIKit", .when(platforms: [.iOS])),
      ]
    ),
    .target(name: "PactSwift", dependencies: ["PactFFI"], swiftSettings: swiftSettings),
    // Provider verification, a product of its own so consumer-only users never build it. It needs no framework
    // beyond PactFFI's: the core's verifier references the same ones as its mock server.
    .target(name: "PactSwiftVerifier", dependencies: ["PactFFI"], swiftSettings: swiftSettings),
    .testTarget(name: "PactFFITests", dependencies: ["PactFFI"], swiftSettings: swiftSettings),
    .testTarget(name: "PactSwiftTests", dependencies: ["PactSwift", "PactFFI"], swiftSettings: swiftSettings),
    .testTarget(
      name: "PactSwiftVerifierTests", dependencies: ["PactSwiftVerifier", "PactFFI"], swiftSettings: swiftSettings),
  ],
  swiftLanguageModes: [.v6]
)
