// swift-tools-version:6.4
import PackageDescription

// Several test processes writing one pact file, as a client's test run does. Scripts/check-parallel-processes runs
// it with `swift test --parallel` (CI), and with xcodebuild's parallel testing on macOS and the iOS simulator (Mac),
// and checks every interaction in every pact file.
// The clone's directory must be named PactSwift, as CI's is: SwiftPM names a path dependency after its directory.
let package = Package(
  name: "ProcessHarness",
  platforms: [.iOS(.v17), .macOS(.v14)],
  dependencies: [.package(path: "../..")],
  targets: [
    .testTarget(name: "HarnessTests", dependencies: [.product(name: "PactSwift", package: "PactSwift")])
  ],
  swiftLanguageModes: [.v6]
)
