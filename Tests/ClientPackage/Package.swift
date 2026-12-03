// swift-tools-version:6.4
import PackageDescription

// A client of PactSwift and PactSwiftVerifier, built in CI the way an app or a library uses it. It depends on PactSwift
// by path here; the release checklist resolves it by URL. It sets no Swift settings (the language mode is the tools'
// default), which shows that PactSwift needs none from a client. CI adds warnings as errors from the command line.
// The package holds a consumer (UserClient) and the provider it talks to (UsersProvider), and UsersRoundTripTests
// checks one against the other through a pact file. UsersProvider is a product too, for Tests/BrokerCheck. With two
// products Xcode makes the scheme UserClient-Package, the only one that tests every target.
// The explicit name keeps the product lookup working in a clone whose folder is not named PactSwift.
let package = Package(
  name: "UserClient",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "UserClient", targets: ["UserClient"]),
    .library(name: "UsersProvider", targets: ["UsersProvider"]),
  ],
  dependencies: [.package(name: "PactSwift", path: "../..")],
  targets: [
    .target(name: "UserClient"),
    .target(name: "UsersProvider"),
    .testTarget(
      name: "UserClientTests",
      dependencies: [
        "UserClient",
        .product(name: "PactSwift", package: "PactSwift"),
        .product(name: "PactSwiftVerifier", package: "PactSwift"),
      ]
    ),
    .testTarget(name: "UsersProviderTests", dependencies: ["UsersProvider"]),
    .testTarget(
      name: "UsersRoundTripTests",
      dependencies: [
        "UserClient", "UsersProvider",
        .product(name: "PactSwift", package: "PactSwift"),
        .product(name: "PactSwiftVerifier", package: "PactSwift"),
      ]
    ),
  ],
  swiftLanguageModes: [.v6]
)
