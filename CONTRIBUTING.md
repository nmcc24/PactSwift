# Contributing to _PactSwift_

Read [CODE_OF_CONDUCT.md][code-of-conduct] first.

## Bug Reports, Feature Requests and Questions

Before submitting a new GitHub issue, please make sure to:

- Read the `README` for [this repo][readme].
- Read other documentation in this repo.
- Search the [existing issues][issues] for similar issues.

If the above doesn't help, please [submit an issue][new-issue] via GitHub.

**Note**: If you want to report a regression (something that has worked before, but broke with a new release), please label your issue with the `regression` label. This enables us to quickly detect and fix regressions.

## Contributing Code

### Finding things to do

The [Core Contributors][core-contributor] usually tag issues that are ready to be worked on and easily accessible for new contributors with the [“good first issue”][good-first-issue] label. If you’ve never contributed to `PactSwift` before, these are a great place to start!

If you want to work on something else, such as a new feature or fixing a bug, it would be helpful if you submit a new issue, so that we can have a chance to discuss it first. We might have some pointers for you on how to get started, or how to best integrate it with existing solutions.

### Prepare the tools

Install Xcode 27.2 (Swift 6.4). There are no other tools to install; the compiler with warnings as errors is the Swift gate.

To work against a locally built Pact core instead of the release asset, build it with `Scripts/build-pact-ffi`, or download the workflow artifact (`gh run download <run> -n PactFFI.xcframework -D build/pact-ffi`; without `-n` the files land in a `PactFFI.xcframework` subfolder and the marker below is missing), and set `PACTSWIFT_FFI_PATH` to a path relative to the package root:

```sh
Scripts/build-pact-ffi                      # or download the workflow artifact into build/pact-ffi
PACTSWIFT_FFI_PATH=build/pact-ffi/PactFFI.xcframework.zip swift test
```

The accepted values are `build/pact-ffi/PactFFI.xcframework.zip`, which `Scripts/build-pact-ffi` and the workflow artifact produce, and `build/pact-ffi/PactFFI.xcframework`, for a zip that you unzipped in place (the script deletes its own unzipped copy, so an old unzipped folder can be stale). `Package.swift` honours the variable only when `build/pact-ffi/build-info.txt` exists, which the script writes and the workflow artifact includes. Any other value, with the marker present, fails with a manifest error that names the variable. With the variable set and no marker, the build silently uses the released core, as every build that resolves PactSwift by URL does.

To confirm which core the manifest chose, run `PACTSWIFT_FFI_PATH=build/pact-ffi/PactFFI.xcframework.zip swift package dump-package --manifest-cache none`: the `CPactFFI` target has a `path` for the local core and a `url` for the released one. (`.build/workspace-state.json` records the same, as a local or remote artifact.) `swift build -v` cannot tell them apart for the zip: SwiftPM extracts both into `.build/artifacts/pactswift/CPactFFI`.

SwiftPM caches the result of evaluating the manifest, and the cache does not see `build-info.txt`. If the override seems ignored after you built the core, run once with `--manifest-cache none`, or run `swift package purge-cache`. Xcode has no such flag: use File > Packages > Reset Package Caches.

`Scripts/build-pact-ffi` needs:

- a `pact-reference` checkout at the pinned commit (`PACT_FFI_COMMIT`), found through `PACT_REFERENCE_DIR` (default `pact-reference`);
- rustup with the pinned toolchain (`RUST_VERSION`) and the three targets `aarch64-apple-darwin`, `aarch64-apple-ios` and `aarch64-apple-ios-sim`.

It pins libc for iOS, checks the header's SHA-256, the exported symbol count and each slice's minimum OS, and writes the zip and its checksum to `build/pact-ffi`.

`Tests/Fixtures/golden-1x` holds pact files that 1.x wrote. They were recorded at the tag `v1-final` with that tag's `Scripts/record-golden`; this branch has no recorder. To re-record them, check out `v1-final`.

A Pact core bump (commit, tag, Rust toolchain or libc pin) also reruns `Scripts/generate-third-party-notices`, which rewrites `THIRD_PARTY_NOTICES`. It needs network access, `cargo-about` 0.9.3 (`cargo install cargo-about --locked --features cli --version 0.9.3`) and jq 1.7.x (macOS 15 ships 1.7.1 as `/usr/bin/jq`; macOS 14 has none; Homebrew's jq 1.8 is refused by the generator, so put a 1.7.x first in `PATH`). A toolchain bump also remakes `Scripts/third-party-notices/std-crates.txt` by the method in its header, and its vendored `licences/std-*.txt`. The Third-party notices workflow fails until the regenerated file is committed.

### Checking out the Code

- Click the “Fork” button in the upper right corner of the [repo][repo].
- Clone your fork (consult [GitHub documentation][fork-docs] about managing your forks):

```sh
git clone git@github.com:<YOUR_GITHUB_USER>/PactSwift.git
cd PactSwift
swift test
```

- Run `swift test` once to check that the package builds and its tests pass before you change anything.

#### Workflow

- Create a new branch to work on with `git checkout -b <YOUR_BRANCH_NAME>`.
  - Branch names should be descriptive of what you're working on, eg: `docs/updating-contributing-guide`, `fix/create-user-crash`.
- Use [good descriptive commit messages][commit-messages] when committing code.
- Write [semantic commit messages][semantic-commit-messages] following this [Conventional Commits][conventional-commits] spec. Pull request titles must follow it too: CI checks them.

## Testing

- Please write unit tests for your code changes.
- Run the tests with `swift test` (set `PACTSWIFT_FFI_PATH` for a local Pact core, as described above) before submitting your Pull Request.
- Once a `v2.*` tag exists, `Scripts/check-api-breaks` compares the public API of PactSwift and PactSwiftVerifier with the newest 2.x tag (CI runs it last in the macOS job). It builds the tag in `.build/out/apidiff`, which takes about 20 seconds from cold. The message `unable to create symbolic link ... .build/debug` that it may print is harmless. Pass `--baseline-dir <dir>` to use a baseline you generated once at the tag, for example when the tag no longer builds. A generated baseline must cover both modules: if it holds only one, SwiftPM tries to build the other from the tag, and when the tag no longer builds, the whole comparison becomes the "could not build the baseline" warning. A new case in a `@nonexhaustive` enum is allowed; any other break fails once 2.0.0 is tagged.
- `Tests/ClientPackage` is a separate package that uses PactSwift and PactSwiftVerifier as a client does. Run `swift test --package-path Tests/ClientPackage` after changing public API.
- Releases follow [Documentation/RELEASING.md][releasing].
- The Swift blocks in `README.md` and `MIGRATION.md` are copies of regions in `Tests/ClientPackage/Tests/UserClientTests/DocExamples`, marked `// docs: begin <id>` and `// docs: end <id>`. Change the region, copy it into the doc, and run `python3 -I Scripts/check-docs`; CI runs it and compiles and runs the regions with the client package.
- Give every test a time limit: `.timeLimit` on the test or its suite, or `executionTimeAllowance` in an XCTest class. `Scripts/check-time-limits` checks this in CI.

## Submitting a Pull Request

When you are ready to submit the PR, everything you need to know about submitting the PR itself is inside our [Pull Request Template][pr-template]. Some best practices are:

- Use a descriptive title.
- Make sure you're not re-committing existing changes made on merged branches.
- Link the issues that are related to your PR in the body.

## After the review

Once a [Core Contributor][core-contributor] has reviewed your PR, you might need to make changes before it gets merged. Address review comments with commits whose subject is `fixup! <subject of the commit it fixes>`, so each round of edits is a visible commit and the reviewer can see exactly what changed since the last look. Before the merge, a maintainer squashes the fixups so that every commit builds and passes CI, and force-pushes only with the maintainers' approval. Pull requests are merged by rebase, never by an admin override. When you are done addressing your review, alert the reviewer in a comment or via GitHub's rerequest review command. See [GitHub's documentation for dealing with Pull Requests][pr-docs].

After your contribution is merged, it’s not immediately available to all users. Your change will be shipped as part of the next release.

## Code of Conduct

Help us keep this project diverse, open and inclusive. Please read and follow our [Code of Conduct][code-of-conduct].

## Thanks for Contributing!

Thank you for taking the time to contribute to the project!

## License

This project is licensed under the terms of the MIT license. See the [LICENSE][license] file.

All contributions to this project are also under this license as per [GitHub's Terms of Service][github-terms-contribution].

> This project is open source under the MIT license, which means you have full access to the source code and can modify it to fit your own needs. You are responsible for how you use _PactSwift_.

<!-- Links: -->
[code-of-conduct]: CODE_OF_CONDUCT.md
[conventional-commits]: https://www.conventionalcommits.org/en/v1.0.0/
[commit-messages]: https://chris.beams.io/posts/git-commit/
[core-contributor]: Documentation/CORE_CONTRIBUTOR.md
[fork-docs]: https://help.github.com/articles/working-with-forks/
[github-terms-contribution]: https://help.github.com/en/github/site-policy/github-terms-of-service#6-contributions-under-repository-license
[good-first-issue]: https://github.com/nmcc24/PactSwift/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22
[issues]: https://github.com/nmcc24/PactSwift/issues
[license]: LICENSE.md
[new-issue]: https://github.com/nmcc24/PactSwift/issues/new/choose
[pr-template]: .github/PULL_REQUEST_TEMPLATE.md
[pr-docs]: https://help.github.com/en/github/collaborating-with-issues-and-pull-requests/requesting-a-pull-request-review
[readme]: https://github.com/nmcc24/PactSwift#readme
[releasing]: Documentation/RELEASING.md
[repo]: https://github.com/nmcc24/PactSwift
[semantic-commit-messages]: https://gist.github.com/joshbuchea/6f47e86d2510bce28f8e7f42ae84c716
