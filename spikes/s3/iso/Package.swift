// swift-tools-version:6.4
import PackageDescription
let package = Package(
  name: "S3Iso",
  platforms: [.macOS(.v14)],
  dependencies: [.package(path: "../s3-lib")],
  targets: [
    // Client with NonisolatedNonsendingByDefault (as Swift 7 / new Xcode 26 projects set it).
    .target(name: "OnLib", dependencies: [.product(name: "PactSwift", package: "s3-lib")],
            swiftSettings: [.enableUpcomingFeature("NonisolatedNonsendingByDefault"), .treatAllWarnings(as: .error)]),
    // Client without it (plain Swift 6 mode).
    .target(name: "OffLib", dependencies: [.product(name: "PactSwift", package: "s3-lib")],
            swiftSettings: [.treatAllWarnings(as: .error)]),
  ],
  swiftLanguageModes: [.v6]
)
