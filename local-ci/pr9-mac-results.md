# PR 9 Mac verification: `local-ci/pr9-fb6ea41`

Run on 2026-12-02 on the owner's Mac. Toolchain: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2, arm64. The branch has 8 commits on `f832eb3` (`0446a3e` to `fb6ea41`). The core is `pact-ffi-0.5.13-1`: `Scripts/check-pact-ffi-release` reports "The release asset matches the pinned checksum".

The branch was not edited. My fixes are in `local-ci/pr9-compile-fixes.patch`, made with `git diff` against `fb6ea41`. Every step after step 1 ran with that patch applied, and each result below says so. Raw logs are in `local-ci/pr9-mac-logs/`, with local paths replaced by `$CHECKOUT`.

## Summary

| Step | Result |
|---|---|
| 1. `swift build --build-tests` (warnings are errors via `Package.swift`) | **Fails.** `0446a3e` builds. `9418802` and every later commit fail on `CString.swift`. The head also fails in `Options+Plan.swift` and three test files. **With the patch** (each fix belongs to one commit), all 8 commits build. |
| 2. `swift test`, full suite (with the patch) | **437 of 438 pass, 1 fails:** `VerificationTests.invalidStateRegexIsACoreFailure`. Per target: PactFFITests 49/49, PactSwiftTests 303/303, PactSwiftVerifierTests 85/86. |
| 2b. `swift test --filter PactSwiftVerifierTests`, 5 runs | Stable. Every run: 86 tests, the same single failure, nothing else (1.16–1.31 s). |
| 3. `check-unsafe`, `check-compile-failures`, `check-upcoming-features`, `swift build -c release` | All pass (with the patch). `check-compile-failures` covers the new `VerifierExecuteOffTheExecutor` case. Also passing: `test-simulator-test-report` (the report script's self-test). Side finding below on `check-unsafe` under macOS. |
| 4. iOS simulator, iOS 27.1 iPhone Duo, iOS 27.2 SDK (with the patch) | `build-for-testing` OK, with warnings as errors. Result: 440 passed, 1 failed (the same test). The `--expect-target` gate saw all three targets run: PactFFITests 48, PactSwiftTests 303, PactSwiftVerifierTests 86. 0 relaunches. |
| 4b. iOS simulator on the iOS 27.2 runtime (iPhone 18 Pro, with the patch) | The same as 27.1: 440 passed, 1 failed (the same test), all three targets ran, 0 relaunches. |
| 5. Generic iOS device `build-for-testing` (with the patch) | OK. All three test bundles link SystemConfiguration, Security and UIKit, and **no IOKit**: 0 undefined `IO…`/`kIO…` symbols, 24 `pactffi_verifier_*` symbols defined. CI's `xcodebuild build … generic/platform=iOS` step also passes. |
| 6. TSan, `swift test --sanitize=thread --filter PactSwiftVerifierTests` (with the patch) | No ThreadSanitizer reports. The only failure is the same test. |

## Step 1: compile errors and the smallest fixes

Command: `swift build --build-tests` at the head, then the same command at each of the 8 commits in a detached checkout. The first failing commit is `9418802`.

| Commit | File:line | Diagnostic | Fix (in the patch) |
|---|---|---|---|
| `9418802` | `Sources/PactFFI/CString.swift:85:5` | for-in loop uses unsafe constructs but is not marked with 'unsafe' [StrictMemorySafety] | `for unsafe copy in unsafe copies { unsafe free(copy) }` (both markers are needed: without the second, 85:24 reports "expression uses unsafe constructs") |
| `9418802` | `Sources/PactFFI/CString.swift:93:14` | no unsafe operations occur within 'unsafe' expression [UnnecessaryUnsafe] | `return try pointers.withUnsafeBufferPointer { … }` without `unsafe` |
| `9418802` | `Sources/PactFFI/CString.swift:95:22` | no unsafe operations occur within 'unsafe' expression | `guard let base = buffer.baseAddress else …` without `unsafe` |
| `1269bb5` | `Sources/PactSwiftVerifier/Options+Plan.swift:209:12` | expression uses unsafe constructs but is not marked with 'unsafe'; note: reference to unsafe initializer 'init(format:_:)' | `String(format:)` is unsafe because it takes C varargs, and `unsafe` isn't allowed outside PactFFI. I replaced it with a private `zeroPadded(_:to:)` helper: `"\(zeroPadded(year, to: 4))-\(zeroPadded(month, to: 2))-\(zeroPadded(day, to: 2))"`. |
| `1269bb5` | `Tests/PactSwiftVerifierTests/OptionsPlanTests.swift:64, 98, 173, 236, 259, 261, 264, 324, 327, 335, 344` | '#require(_:_:)' is redundant because 'URL(string: …)' never equals 'nil' | `Provider.url`, `stateChangeURL` and `buildURL` are `URL?`, so `#require` infers `T == URL?`. Fix: `try #require(URL(string: "…")) as URL`. |
| `2814dd1` | `Tests/PactSwiftVerifierTests/VerificationTests.swift:148:69` | the same `#require` error | the same fix |
| `2814dd1` | `Tests/PactSwiftVerifierTests/VerificationTests.swift:40` | in the `#expect` expansion: "left side of nil coalescing operator '??' has non-optional type 'String?', so the right side is never used" and "result of call to 'contains' is unused" | `let output = error.failedReport?.output ?? ""`, then `#expect(!output.contains("\u{1B}["))` |
| `2be7d86` | `Tests/PactSwiftVerifierTests/ThreadingTests.swift:73` | in the `#expect` expansion of `reports.allSatisfy(\.passed)`: call can throw, but it is not marked with 'try' (rethrows with a key path) | `#expect(reports.allSatisfy { $0.passed })` |

Each fixed file is touched by exactly one of the 8 commits, so each fix can be a `fixup!` of that commit. I checked this: with the fixes applied as of each commit, `swift build --build-tests` passes at all 8 (`0446a3e` needs none). Those per-commit builds used a first version of the patch that differed only in one comment's wording (see the `check-unsafe` side finding). The final patch was rebuilt at the head.

Other `\.keyPath` arguments inside `#expect` compile, for example `map(\.description)` in `VerificationTests` and `filter(\.isNumber)` in PactSwiftTests. Only the `allSatisfy` one fails.

## Step 2: the one failing test

`VerificationTests.invalidStateRegexIsACoreFailure` (`VerificationTests.swift:154`), on macOS, iOS and under TSan:
```
expected coreFailure, got Optional(provider verification failed: the Pact core verified no interaction
Check that the pact sources hold pacts, that Provider(name:) is the provider name in the pacts (a directory source verifies only that provider's pacts), and that the filter selects at least one interaction.

Verifier output:

Verifying a pact between VerifierTestConsumer and VerifierTestProvider
)
```
Cause: with `filter: .states(["("])`, core 0.5.13 doesn't fail on the invalid regular expression. It matches no interaction and returns 0, and the core's output is only the pact header. PR 9's new zero-interaction rule then throws `verificationFailed` instead of `coreFailure`. So the user still gets a failure, but the test assumed the wrong error case. This failure isn't a compile problem and the fix isn't obvious, so I didn't add it to the patch. Options:
1. Change the test to what the core does: expect `.verificationFailed` with `report.interactions.isEmpty`. Rename it, for example `invalidStateRegexVerifiesNothing`. This is the smallest change.
2. Validate filter values in `Options.plan()` and throw `invalidOptions`. But Swift `Regex` syntax isn't the Rust `regex` crate's, so a Swift check could reject patterns the core accepts. I don't recommend it.

## Step 3: side finding on `Scripts/check-unsafe` under macOS

Its pattern `\bunsafe\b|…` is passed to `git grep -E`. On macOS that uses the platform's POSIX ERE, which has no `\b`, so **the word "unsafe" is never matched on a Mac.** The pointer types and `@unchecked` are still caught. CI runs this check on `ubuntu-latest`, where `\b` works, so CI is not affected. I found it because the first version of my patch had the word in a comment outside PactFFI and `check-unsafe` still passed. `git grep -w` found it. The patch's comment is reworded: `git grep -nwE 'unsafe|@unchecked'` and the pointer pattern both find 0 matches outside PactFFI with the patch applied. Possible fix: `git grep -nwE 'unsafe|@unchecked' …` plus the pointer pattern without `\b`, or `git grep -P`.

## Step 4: iOS simulator

Flow as in `.github/workflows/build.yml`. The script is `local-ci/pr9-mac-logs/ios-run.sh`:
- `xcodebuild build-for-testing -scheme PactSwift-Package -destination id=$UDID` with `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet`;
- `simctl bootstatus -b`;
- `xcodebuild test-without-building` with a result bundle;
- `xcresulttool get test-results summary` and `export diagnostics`;
- `Scripts/simulator-test-report --expect-target PactFFITests --expect-target PactSwiftTests --expect-target PactSwiftVerifierTests`.

`xcodebuild -list` shows the `PactSwift-Package` scheme.

iOS 27.1, device "PR9 Spike iPhone Duo" (the 27.1 runtime has no other device type), iOS 27.2 SDK. Report (`ios-27.1/report.txt`):
```
Simulator tests (bundle): 440 passed, 1 failed
Swift Testing run (PactFFITests, launch 1): 48 tests in 1 suites passed after 0.511 s
Swift Testing run (PactSwiftTests, launch 1): 303 tests in 37 suites passed after 3.675 s
Swift Testing run (PactSwiftVerifierTests, launch 1): 86 tests in 9 suites failed after 1.243 s with 1 issues
Expected test targets: PactFFITests, PactSwiftTests, PactSwiftVerifierTests (all ran)
Relaunches: 0
Failed: VerificationTests.invalidStateRegexIsACoreFailure() (seen in result bundle, xcodebuild's Failing tests list, Swift Testing output)
```
`simulator-test-report` exit 65, from the one failing test.

## Step 5: device linking

`xcodebuild build-for-testing -scheme PactSwift-Package -destination 'generic/platform=iOS'`: OK. `otool -L` of `PactSwiftVerifierTests.xctest/PactSwiftVerifierTests` (Debug-iphoneos):
```
/System/Library/Frameworks/SystemConfiguration.framework/SystemConfiguration
/System/Library/Frameworks/Security.framework/Security
/System/Library/Frameworks/UIKit.framework/UIKit
```
No IOKit. `nm -u` shows 0 `IO…` symbols, and 24 `pactffi_verifier_*` symbols are defined. The PactFFITests and PactSwiftTests bundles are the same.

## Step 6: TSan

`swift test --sanitize=thread --filter PactSwiftVerifierTests` on macOS: 86 tests, 0 `WARNING: ThreadSanitizer`, 1 failure (the same test).

## Step 4b: iOS 27.2 runtime

I installed the iOS 27.2 runtime (24B114) with `xcodebuild -downloadPlatform iOS -buildVersion 27.2` at the owner's request. `Scripts/ci-simulator 'iOS 27.2'` now finds the iPhone 18 Pro that the install created. I ran the same flow with the patch (`ios-27.2/report.txt`):
```
Simulator tests (bundle): 440 passed, 1 failed
Swift Testing run (PactFFITests, launch 1): 48 tests in 1 suites passed after 1.367 s
Swift Testing run (PactSwiftTests, launch 1): 303 tests in 37 suites passed after 31.553 s
Swift Testing run (PactSwiftVerifierTests, launch 1): 86 tests in 9 suites failed after 1.442 s with 1 issues
Expected test targets: PactFFITests, PactSwiftTests, PactSwiftVerifierTests (all ran)
Time to first test: 28.1 s
Relaunches: 0
Failed: VerificationTests.invalidStateRegexIsACoreFailure()
```
This was the first boot of a new simulator, so time to first test and PactSwiftTests' 31.6 s include first-boot work.
