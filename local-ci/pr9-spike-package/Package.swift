// swift-tools-version:6.4
import PackageDescription

let package = Package(
  name: "VerifierSpike",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "Spike", targets: ["Spike"]),
    .library(name: "Extra", targets: ["Extra"]),  // a second product, to see which schemes Xcode generates
  ],
  targets: [
    .binaryTarget(name: "CPactFFI", path: "PactFFI.xcframework"),
    .target(
      name: "Spike",
      dependencies: ["CPactFFI"],
      linkerSettings: [
        .linkedFramework("SystemConfiguration"),
        .linkedFramework("Security"),
        .linkedFramework("IOKit", .when(platforms: [.macOS])),
        .linkedFramework("UIKit", .when(platforms: [.iOS])),
      ]
    ),
    .target(name: "Extra"),
    .testTarget(name: "SpikeTests", dependencies: ["Spike"]),
  ],
  swiftLanguageModes: [.v6]
)
