# PR 34 (ci/client-package @ fbcfdf7): Mac checks (brief 5.1)

Mac: macOS 27.2.1 arm64, Xcode 27.2 (27B52), Apple Swift 6.4.2 (swiftlang-6.4.2.1.9), SwiftPM's default build
system (swiftbuild). Fresh clone in `$TMPDIR/pactswift-h1/client-checkout` (directory NOT named PactSwift), plus a
worktree of the same commit at `$TMPDIR/pactswift-h1/PactSwift`. Nothing was pushed to the PR branch.

## 1. Package identity

| Checkout dir | Manifest | `swift package resolve` |
|---|---|---|
| `client-checkout` | as committed, `.package(path: "../..")` | **fails**: `error: 'clientpackage': unknown package 'PactSwift' in dependencies of target 'UserClientTests'; valid packages are: 'client-checkout' (at '…/pactswift-h1/client-checkout')` |
| `client-checkout` | `.package(name: "PactSwift", path: "../..")` | resolves, **no warning** (resolve, `dump-package` and `swift build --build-tests` print none); builds. `show-dependencies` still shows the identity `client-checkout`: the name only aliases it for `.product(…, package: "PactSwift")`. |
| `PactSwift` | as committed | resolves, no warning; identity `pactswift` |

So with tools 6.4, `.package(name:path:)` is not reported as deprecated, and it makes the client independent of the
directory name. The PR's note ("it is deprecated, and SwiftPM takes the identity from the path anyway") is half
right: the identity does come from the path, but the `name:` makes the product reference work, with no warning.

## 2. Release test

From the checkout named `PactSwift`:
```
swift test --package-path Tests/ClientPackage -c release --disable-testable-imports -Xswiftc -warnings-as-errors
```
Exit 0, no warnings. `Build complete! (9.59 secs)`; XCTest: `Executed 0 tests, with 0 failures (0 unexpected)`;
Swift Testing: `missingRequestFailsAndWritesNothing()` and `fetchesAUser()` passed,
`Test run with 2 tests in 1 suite passed after 0.023 seconds.`

## 3. Release flags of PactSwift

The same command with `-v` (clean `.build`): 3 `swift-frontend` invocations with `-module-name PactSwift`. All 3 have
`-O` and `-whole-module-optimization`; none has `-Onone`, `-enable-testing` or `-primary-file`.
`-target arm64-apple-macos14.0`. (`swift build -c release` of the client alone doesn't build PactSwift: only the test
target depends on it. `swift build` has no `--disable-testable-imports`: `error: Unknown option`.)

## 4. Deployment targets

- macOS: `vtool -show-build Tests/ClientPackage/.build/out/Products/Release/PactSwift.o` → `platform MACOS`,
  `minos 14.0`, `sdk 27.2`.
- iOS: `xcodebuild build -scheme PactSwift -destination 'generic/platform=iOS' -configuration Release ARCHS=arm64
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES` → exit 0; `Build/Products/Release-iphoneos/PactSwift.o` → `platform IOS`,
  `minos 17.0`.

## 5. Schemes

- Root `xcodebuild -list`: workspace "PactSwift", schemes: `PactSwift`.
- `Tests/ClientPackage` `xcodebuild -list`: workspace "UserClient", schemes: `UserClient`.

## 6. Floor mutation (not committed)

`Tests/ClientPackage/Sources/UserClient/FloorProbe.swift` with `let value = Mutex(0)` (Synchronization, macOS 15):
`swift build` fails with `error: 'Mutex' is only available in macOS 15.0 or newer` and
`error: 'init(_:)' is only available in macOS 15.0 or newer` (note: add '@available' attribute). File removed.

## 7. Core zip downloads

SwiftPM with a fresh `--cache-path`:
- root package first: `Downloading binary artifact …/pact-ffi-0.5.13-1/PactFFI.xcframework.zip`, `Downloaded … (11.16s)`
  (44.7 MB); then the client package with the same cache: `Fetched … from cache (2.39s)`. **1 download for the 2
  workspaces** while the cache is shared.
- client first with a cold cache: 1 download (10.65s). With `--disable-dependency-cache`: 1 download per resolve
  (10.38s). So each workspace downloads it once when there's no shared cache (CI with no SwiftPM cache: 2 per run).
- xcodebuild (`-resolvePackageDependencies -scheme PactSwift -clonedSourcePackagesDirPath <fresh>`): the artifact
  lands in `<dir>/artifacts/pactswift/CPactFFI/PactFFI.xcframework`, but xcodebuild prints nothing about downloading
  or cache use, and ignored `-packageCachePath` (no directory was created), so its count isn't measurable from the
  log.
