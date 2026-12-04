// swift-tools-version:6.4
import Foundation  // FileManager: the maintainer-clone check below
import PackageDescription

// The Pact core, built by .github/workflows/build_libpact_ffi.yml. A rebuild gets a new
// release tag (pact-ffi-<version>-<revision>), so the checksum of a tag never changes.
// Scripts/check-pact-ffi-release reads both lines: keep them literal.
let pactFFIURL = "https://github.com/nmcc24/PactSwift/releases/download/pact-ffi-0.5.13-1/PactFFI.xcframework.zip"
let pactFFIChecksum = "d479390521950e2637c68d4843737dfae528883ab738ac04fd5f81792b7c4527"

// Maintainers only (CONTRIBUTING.md): PACTSWIFT_FFI_PATH selects a locally built core, and only in a clone where
// Scripts/build-pact-ffi (or the downloaded workflow artifact) has filled build/pact-ffi. build/ is git-ignored, so a
// checkout that SwiftPM or Xcode makes of PactSwift never has it: a client build always uses the checksummed core.
// While SwiftPM resolves a URL dependency it may evaluate this manifest with Context.packageDirectory set to "/", so the
// probe below can look at /build/pact-ffi/build-info.txt on the host; that file does not exist on a stock macOS.
// import Foundation is for FileManager only.
let localFFIPaths = ["build/pact-ffi/PactFFI.xcframework.zip", "build/pact-ffi/PactFFI.xcframework"]

func cPactFFITarget() -> Target {
  let release = Target.binaryTarget(name: "CPactFFI", url: pactFFIURL, checksum: pactFFIChecksum)
  guard let path = Context.environment["PACTSWIFT_FFI_PATH"], !path.isEmpty,
    FileManager.default.fileExists(atPath: Context.packageDirectory + "/build/pact-ffi/build-info.txt")
  else { return release }
  guard localFFIPaths.contains(path) else {
    fatalError("PACTSWIFT_FFI_PATH must be \(localFFIPaths.joined(separator: " or ")), not \(path)")
  }
  return .binaryTarget(name: "CPactFFI", path: path)
}
let cPactFFI = cPactFFITarget()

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
