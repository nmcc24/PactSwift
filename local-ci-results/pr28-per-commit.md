# PR #28 (fix/core-executor): clean build of each commit

The five commits in ef22934..4741b6a, oldest first. Each was checked out detached in a separate worktree and built
after `rm -rf .build`, with:

```
swift build --build-tests -Xswiftc -warnings-as-errors
```

Machine: Xcode 27.2 (Swift 6.3), M1 Pro, macOS 27.2.1. Each build ran once.

| Commit | Subject | Exit | Warnings | Errors | Wall time |
|---|---|---|---|---|---|
| 069b7f9 | fix: Run every Pact core call on one serial executor | 0 | 0 | 0 | 19 s |
| 01daf64 | test: Cover the Pact core executor | 0 | 0 | 0 | 17 s |
| 6fb72a3 | test: Check that a timed-out run leaves no server in the core | 0 | 0 | 0 | 17 s |
| 89c2889 | docs: Say what stopping the mock server guarantees | 0 | 0 | 0 | 16 s |
| 4741b6a | test: Report which side stalled when a core round trip fails | 0 | 0 | 0 | 15 s |

No build printed a `warning:` or `error:` line, so there is nothing to quote.
