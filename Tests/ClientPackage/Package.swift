// swift-tools-version:6.4
import PackageDescription

// A client of PactSwift, built in CI the way an app or a library uses it. It depends on PactSwift by path here; the
// release checklist resolves it by URL. It sets no Swift settings (the language mode is the tools' default), which
// shows that PactSwift needs none from a client. CI adds warnings as errors from the command line.
// The clone's directory must be named PactSwift, as CI's is: SwiftPM names a path dependency after its directory.
let package = Package(
  name: "UserClient",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "UserClient", targets: ["UserClient"])],
  dependencies: [.package(path: "../..")],
  targets: [
    .target(name: "UserClient"),
    .testTarget(
      name: "UserClientTests",
      dependencies: ["UserClient", .product(name: "PactSwift", package: "PactSwift")]
    ),
  ],
  swiftLanguageModes: [.v6]
)
