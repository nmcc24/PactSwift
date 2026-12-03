// swift-tools-version:6.4
import PackageDescription

// Verifies a pact against a real Pact Broker. Only Scripts/broker-check runs it: the script starts the broker in a
// container and passes its address and credentials in the environment. No other CI step builds or tests this
// package, so its tests may require the broker without any test being skipped.
// It depends on PactSwift by path and on the client package, which holds the consumer (UserClient) and the provider
// (UsersProvider) the check uses. Like the client package, it sets no Swift settings.
let package = Package(
  name: "BrokerCheck",
  platforms: [.iOS(.v17), .macOS(.v14)],
  dependencies: [
    .package(name: "PactSwift", path: "../.."),
    .package(name: "UserClient", path: "../ClientPackage"),
  ],
  targets: [
    .testTarget(
      name: "BrokerCheckTests",
      dependencies: [
        .product(name: "PactSwift", package: "PactSwift"),
        .product(name: "PactSwiftVerifier", package: "PactSwift"),
        .product(name: "UserClient", package: "UserClient"),
        .product(name: "UsersProvider", package: "UserClient"),
      ]
    )
  ],
  swiftLanguageModes: [.v6]
)
