# Roadmap spikes (local run)

Machine: maintainer's Mac, macOS 27.2 (Darwin 27.2.0, arm64), Xcode 27.2 (27B52),
Apple Swift 6.4.2 (swiftlang-6.4.2.1.9). Base: `main` at `0b2a8b5`. Default SwiftPM build system on 6.4
is swiftbuild; `--build-system native` checked where noted.

## S3a: `@nonexhaustive public enum` (SE-0487) on Swift 6.4

**Answer: works with no flag.** It is not in `-print-supported-features` (neither upcoming nor
experimental: the only related entry is the upcoming `NonfrozenEnumExhaustivity`, enabled in 6), so
it is a plain language feature in 6.4.

Scratch packages: `s3a` (library `Lib` + executable `Client`, same package) with the real manifest's
settings (tools 6.4, `.v6`, `treatAllWarnings(as: .error)`, `strictMemorySafety()`, the six upcoming
features), and `s3a-client`, a separate package depending on `s3a` by path.

```swift
@nonexhaustive
public enum E: Error, Sendable {
  case invalidPact(reason: String)
  case verificationFailed(mismatches: [String])
}
```

1. **Library compiles**: `swift build` → `Build complete!`, no warning. Added to the real
   `PactError` locally (`@nonexhaustive` on `public enum PactError`): `swift build` and
   `swift build --build-tests` complete with no warning (the tests' exhaustive switches on
   `PactError` are in the same package, so unaffected). `Scripts/check-upcoming-features` passes
   (exit 0, "All of them are enabled in Package.swift, and every Swift target uses them.").
   Change reverted; it is not on this branch.
2. **Client in another package, exhaustive `switch` without `@unknown default`:**
   - Swift 6 mode (with or without warnings as errors, swiftbuild and native):
     **error** `switch covers known cases, but 'E' may have additional unknown values, possibly
     added in future versions` + note `handle unknown values using "@unknown default"`.
   - Swift 5 mode: **warning** `... possibly added in future versions; this is an error in the
     Swift 6 language mode` (so an error under warnings-as-errors).
   - Client in **the same package** (other module): no diagnostic at all, Swift 6 or 5 mode.
     SE-0487 treats the package as one domain.
3. **`catch let e as E` then `switch e` with `@unknown default`** in the other package compiles with
   warnings as errors and binds associated values: `case .verificationFailed(let m)` printed
   `bound ["m1"]`.
4. **Inside the defining module**: an exhaustive switch without `@unknown default` compiles with no
   diagnostic; one *with* `@unknown default` also compiles with no warning (no "default will never
   be executed"), under warnings as errors. Same for another module of the same package.
   So the attribute changes nothing for PactSwift's own code or its own test targets; only
   consumers in other packages must add `@unknown default` (an error for Swift 6 clients).
