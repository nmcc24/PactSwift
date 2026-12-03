# Spike S1b: `UsersProvider` as a target only

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2. A fresh clone of `nmcc24/PactSwift` at `origin/main` `bcc9d3c`, in a folder named `PactSwift`. The scratch changes to `Tests/ClientPackage` are in `local-ci/verifier-integration-s1b.patch`:

- a target `UsersProvider` (`public struct UsersService { public init() {} }`), with **no product**;
- a test target `UsersProviderTests` (`@Test func links()`);
- a test target `UsersRoundTripTests` on `UserClient`, `UsersProvider` and the `PactSwiftVerifier` product (`@Test func linksBoth()`);
- the `UserClient` product and `UserClientTests` are unchanged.

## Results

| Step | Result |
|---|---|
| `xcodebuild -list` | **One scheme: `UserClient`.** |
| `xcodebuild build-for-testing -scheme UserClient -configuration Release -destination generic/platform=iOS -derivedDataPath <fresh> CODE_SIGNING_ALLOWED=NO` | exit 0. Three test bundles built: `Release-iphoneos/UsersRoundTripTests.xctest`, `UserClientTests.xctest` and `UsersProviderTests.xctest`. |
| Simulator: `build-for-testing` / `test-without-building -scheme UserClient`, iOS 27.2 (iPhone 18 Pro) | Both exit 0, `** TEST EXECUTE SUCCEEDED **`. **All three test targets ran:** UsersRoundTripTests 1/1 (`linksBoth()`), UsersProviderTests 1/1 (`links()`), UserClientTests 2/2 (`fetchesAUser()`, `missingRequestFailsAndWritesNothing()`). The result bundle summary says `Passed`, 4 tests, 4 passed, 0 failed, 0 skipped. |

No compiler errors or warnings. The only `warning:` lines in the device log come from Xcode's `appintentsmetadataprocessor`, three times, each reading "Metadata extraction skipped, no AppIntents.framework dependency found". That's a build tool's note, not a diagnostic from this code.

Swift Testing lines from the simulator run:
```
✔ Test run with 1 test in 0 suites passed after 0.003 seconds.
✔ Test run with 1 test in 0 suites passed after 0.002 seconds.
✔ Test run with 2 tests in 1 suite passed after 0.127 seconds.
** TEST EXECUTE SUCCEEDED **
```

**Answer:** with `UsersProvider` as a target only, Xcode lists a single scheme, `UserClient`. It holds every test target, builds all three bundles for a device in Release, and runs all three on the simulator. Today's CI lines with `-scheme UserClient` would keep working unchanged, unlike the two-product shape of S1, where `UserClient` built no tests.
