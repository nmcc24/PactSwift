// swift-tools-version:6.4
import PackageDescription

// Spike S1: the client package with a second library product and a test target on both PactSwift products.
let package = Package(
  name: "UserClient",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "UserClient", targets: ["UserClient"]),
    .library(name: "UsersService", targets: ["UsersService"]),
  ],
  dependencies: [.package(name: "PactSwift", path: "../..")],
  targets: [
    .target(name: "UserClient"),
    .target(name: "UsersService"),
    .testTarget(
      name: "UserClientTests",
      dependencies: ["UserClient", .product(name: "PactSwift", package: "PactSwift")]
    ),
    .testTarget(
      name: "UsersRoundTripTests",
      dependencies: [
        "UserClient", "UsersService",
        .product(name: "PactSwift", package: "PactSwift"),
        .product(name: "PactSwiftVerifier", package: "PactSwift"),
      ]
    ),
  ],
  swiftLanguageModes: [.v6]
)
