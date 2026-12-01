# Local CI results for PR #26 at c1b7b12

GitHub's hosted macOS runners were not being acquired, so the `apple` job's test steps from
`.github/workflows/build.yml` were run on a local Mac (Xcode 27.2, Swift 6.4.2, pact-ffi 0.5.13).

- `test-summary-macos.txt`, `test-summary-ios.txt`: pass and fail counts, failing tests (none)
- `pact-diff-macos.txt`, `pact-diff-ios.txt`: `Scripts/pact-diff Tests/Fixtures/golden-1x <generated> Tests/Fixtures/expected-diffs.json`
- `pact-diff-suggest-macos.txt`, `pact-diff-suggest-ios.txt`: the same with `--suggest`
- `warnings.txt`: compiler warnings (none)

The macOS and iOS pact-diff outputs are identical: 131 files compared, 174 differences (0 explained,
`expected-diffs.json` has no entries yet), 177 problems. The 3 extra problems are in
`pactContractTests-sanity.json`: a duplicate description in the golden file and two interactions only
in the generated file. `--suggest` groups the 174 differences into 19 stub entries.

The iOS tests ran on an iOS 27.1 simulator; CI uses 27.2.
