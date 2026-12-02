// swift-tools-version:6.4
import PackageDescription
let package = Package(
  name: "S3Tests",
  platforms: [.macOS(.v14), .iOS(.v17)],
  dependencies: [.package(path: "../s3-lib")],
  targets: [
    .testTarget(name: "S3Tests", dependencies: [.product(name: "PactSwift", package: "s3-lib")]),
  ],
  swiftLanguageModes: [.v6]
)
