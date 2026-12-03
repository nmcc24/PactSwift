# Verifier integration spikes: S1, S2, S3, B0

Run on 2026-12-03 on the owner's Mac: Xcode 27.2 (27B52), Apple Swift 6.4.2, macOS 27.2.1, core `pact-ffi` 0.5.13. Base: `local-ci/verifier-integration-spike` at `d1324e8`, on `main` at `bcc9d3c` (PR #45 merged). PactSwift's sources weren't changed and nothing was installed. The simulator is iOS 27.2 (24B114), iPhone 18 Pro.

The scratch package is in `local-ci/verifier-integration-spike/ClientSpike/`. I ran it as `Tests/ClientSpike` (a copy of `Tests/ClientPackage`, so `path: "../.."` resolves the same way) in a clone whose folder is named `PactSwift`. The raw records are in `local-ci/verifier-integration-spike/records/`.

## Summary

| # | Answer |
|---|---|
| S1 | **Builds, links and runs on all platforms.** A second product `UsersService`, plus a test target on both `PactSwift` and `PactSwiftVerifier`, works in debug and release on macOS, on the simulator, and in a Release build for testing on a device. No linker warnings, and the core is linked once. The schemes are `UserClient`, `UserClient-Package` and `UsersService`; only `UserClient-Package` has a test action. Building for a device with `-scheme UserClient` succeeds but **builds no test bundle**. Times on this Mac: a cold simulator build takes 13 s and the run 7 s; warm, 2 s and 4 s. |
| S2 | **The round trip works as the brief assumed.** The core requests `GET /users/42` after the state change answers `{"id":42}`, so `fromProviderState` takes its value from that response. The state-change body is `{"action":"setup","params":{...},"state":"..."}`, and its params values are JSON strings (`{"name":"Mary"}`). `.v2` fails with `provider verification failed: 3 of 4 interactions failed`, and each mismatch line is `$ -> Actual map is missing the following keys: name`. The 500 case gives `expected 200 but was 500`. The pact specification version is `3.0.0`. macOS (debug and release) and the simulator agree, **except that the order of some lines in the core's output is not stable** (see S2.6). |
| S3 | As expected. With `{}` from the state handler, the core falls back to the example and requests `GET /users/1`, which gets a 404. Only `a request for a user` fails, with `$ -> Actual map is missing the following keys: id, name` and `expected 200 but was 404`. |
| B0 | **Docker Desktop 4.100.0 (CLI 29.9.3) is installed on the Mac but wasn't running**: its daemon socket is absent. I didn't start it. Apple's `container`, colima, OrbStack, podman and lima aren't installed. On the VM runner `pactswift-runner-1` (macOS 27.2, "Apple M1 Pro (Virtual)"), `kern.hv_support` is **0** and there's no `docker`. The host's value is 1. |

## S1: client package shape

**Commands** (from `Tests/ClientSpike`):

- `xcodebuild -list`
- `swift test -c debug|release --disable-testable-imports -Xswiftc -warnings-as-errors`, cold (new `.build`) and then warm.
- `xcodebuild build-for-testing` and then `test-without-building` with each listed scheme, `-destination id=<iOS 27.2 UDID>`, `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet`. The cold run used a new `-derivedDataPath`, and the warm run reused it.
- `xcodebuild build-for-testing -scheme UserClient-Package -configuration Release -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO …`, cold and then warm. I ran the same command with `-scheme UserClient` too.

**The scratch package:** `Package.swift` declares both products, an empty `UsersService` target and a `UsersRoundTripTests` test target that depends on `UserClient`, `UsersService`, `PactSwift` and `PactSwiftVerifier`. `LinkTests.bothProductsLinkAndRun` runs one `Pact.run` through `UsersAPI`, then verifies an empty directory with `ProviderVerifier()` and expects `.verificationFailed` with no interactions.

**Scheme list** (`records/s1-xcodebuild-list.txt`):
```
Information about workspace "UserClient":
    Schemes:
        UserClient
        UserClient-Package
        UsersService
```

**Results:**

| Run | Result | Time |
|---|---|---|
| `swift test` debug, cold / warm | pass: "Test run with 1 test" and "Test run with 2 tests" (UserClientTests); no warnings | 17 s / 2 s |
| `swift test` release, cold / warm | pass, the same | 15 s / 2 s |
| simulator, `UserClient-Package`, cold | build-for-testing 0, test-without-building 0; both runs passed | build 13 s, test 7 s |
| simulator, `UserClient-Package`, warm | the same | build 2 s, test 4 s |
| simulator, `UserClient` | build 0; test `xcodebuild: error: Scheme UserClient is not currently configured for the test-without-building action.` (exit 66) | |
| simulator, `UsersService` | build 0; test: the same error for `UsersService` (exit 66) | |
| device Release build-for-testing, `UserClient-Package`, cold / warm | exit 0; `Release-iphoneos/UsersRoundTripTests.xctest` and `UserClientTests.xctest` built | 26 s / 37 s |
| device Release build-for-testing, `UserClient` (today's CI line) | **exit 0, but no `.xctest` is built** | |

- **Linking:** none of the logs has a `warning:`, a `duplicate symbol` or an `ld:` line.
- **The core is linked once:** in the device `UsersRoundTripTests` binary, `nm -U` lists `_pactffi_verifier_execute` and `_pactffi_create_mock_server_for_transport` once each, and 284 defined `_pactffi_` symbols in all.
- **`otool -L`:** SystemConfiguration, Security, UIKit, Foundation, XCTest, Testing and the Swift libraries. No IOKit.

**Deviations:**

- The simulator was already booted, so the times include no boot.
- The "cold" times are much shorter than the brief's estimate of 3 to 6 minutes. A new derived-data folder doesn't clear Xcode's shared module and compilation caches, and this Mac had built PactSwift shortly before. Expect a CI VM's cold time to be higher.
- The warm device build took longer than the cold one (37 s against 26 s). That's one sample each, so treat it as noise.

**Answers for the brief:**

- Commit 1 must switch the device step to `-scheme UserClient-Package`. As the brief predicted, `UserClient` silently builds no tests.
- I found no duplicate-symbol problem, so the stop condition of section 4 doesn't apply.

## S2: round trip against core 0.5.13

**Command:** `SpikeRoundTripTests.roundTrip`, a test with four scenarios.

- **Consumer side:** each run first writes the four interactions of section 6.3 with `Pact.run`, one run per interaction, into a new temporary directory. The `merge` writer is used, as `main` still has `writer:`. The client calls are `URLSession` requests made in the test, not `UsersAPI`.
- **Provider side:** it then runs `ProviderVerifier().verify` against `SpikeProvider`, an `NWListener` on `127.0.0.1:0`. The provider's store starts ids at 42; its state handler resets and seeds the store, and it logs every request.
- **Options:** `.directories([dir])`, `stateChangeURL: <base>/_pact/provider-states`, `requestTimeout: .seconds(5)`.
- **Where it ran:** on macOS in debug (`SPIKE_OUTPUT=… swift test --disable-testable-imports -Xswiftc -warnings-as-errors`) and release (`-c release`), and on the iOS 27.2 simulator (`TEST_RUNNER_SPIKE_OUTPUT=… xcodebuild test-without-building -scheme UserClient-Package`).
- **Outcome:** every run passed, as the scenarios expected: `.v1` passes, and the others fail verification. The full records are in `records/{macos-debug,macos-release,ios-27.2}/*.txt`.

### S2.1 The pact file as written

Full JSON: `records/macos-debug/s2-v1.txt`, under "pact file".

- **Interaction order:** sorted by description: missing user, user, all users, create.
- **Metadata:** `pactSpecification.version` is `"3.0.0"`; `pactRust` is `ffi 0.5.13`, `mockserver 2.2.7`, `models 1.3.18`; `pactSwift.version` is `"2.0.0-dev"`.
- **Provider states:** `"a user exists"` has `"params": {"name": "Mary"}`; the states without params have no `params` key.
- **`a request for a user`:**
  - `request.path` is `"/users/1"`;
  - `request.generators.path` is `{"expression": "/users/${id}", "type": "ProviderState"}`;
  - `request.matchingRules.path` is `{"combine":"AND","matchers":[{"match":"equality"}]}`;
  - the response rules are `$.id` integer and `$.name` type.
- **`a request for all users`:** `$` is `{"match":"type","min":1}`, plus `$[*].id` integer and `$[*].name` type.
- **`a request to create a user`:** the request rule is `$.name` type. The response header rule `Location` is `{"match":"regex","regex":"^/users/[0-9]+$"}`, with example `"/users/1"`.

### S2.2 Requests and state changes (the same in every run, on every platform)

The provider's request log, in order (`.v1`, `.v2` and the 500 case):
```
POST /_pact/provider-states
GET /users/99
POST /_pact/provider-states
GET /users/42
POST /_pact/provider-states
GET /users
POST /_pact/provider-states
POST /users
```
The state-change request bodies, verbatim:
```
{"action":"setup","params":{},"state":"no users exist"}
{"action":"setup","params":{"name":"Mary"},"state":"a user exists"}
{"action":"setup","params":{},"state":"two users exist"}
{"action":"setup","params":{},"state":"no users exist"}
```
- The core sends one state change per interaction, before it, with `action: "setup"`. There's no teardown request.
- **`params` is always there**, as `{}` when the state has none, and string params stay JSON strings.
- **`fromProviderState`:** after the state handler answered `200 {"id":42}`, the core requested `GET /users/42`. The value comes from the state-change response.
- **Order:** the core verifies in the file's order (sorted by description), and the order of requests was the same in all 4 macOS-debug runs (the first and three reruns), the release run and the simulator run.
- **Headers:** `Location: /users/42` from the provider matched the regex, and the output prints the pact's example: `"Location" with value "/users/1" (OK)`.

### S2.3 `.v2` (the provider renames `name` to `fullName`)

`VerificationError.description`, lines 1 to 4:
```
provider verification failed: 3 of 4 interactions failed
- user-client: a request for a user (given a user exists): $ -> Actual map is missing the following keys: name
- user-client: a request for all users (given two users exist): $[1] -> Actual map is missing the following keys: name; $[0] -> Actual map is missing the following keys: name
- user-client: a request to create a user (given no users exist): $ -> Actual map is missing the following keys: name
```
Then a blank line, `Verifier output:`, a blank line and the core's output, which ends in `There were 3 pact failures`.

The `InteractionResult` values:
```
- consumer=user-client description=a request for a missing user states=["no users exist"] passed=true pending=false
- consumer=user-client description=a request for a user states=["a user exists"] passed=false pending=false
  mismatch: $ -> Actual map is missing the following keys: name
- consumer=user-client description=a request for all users states=["two users exist"] passed=false pending=false
  mismatch: $[1] -> Actual map is missing the following keys: name
  mismatch: $[0] -> Actual map is missing the following keys: name
- consumer=user-client description=a request to create a user states=["no users exist"] passed=false pending=false
  mismatch: $ -> Actual map is missing the following keys: name
```
The extra `email` key the provider returns failed nothing, in `.v1` or in `.v2`.

### S2.4 Status 500 (`GET /users/{id}` always answers 500)

```
provider verification failed: 2 of 4 interactions failed
- user-client: a request for a missing user (given no users exist): expected 404 but was 500
- user-client: a request for a user (given a user exists): $ -> Actual map is missing the following keys: id, name; expected 200 but was 500
```
The mismatch lines:
- missing user: `expected 404 but was 500`;
- user: `$ -> Actual map is missing the following keys: id, name`, then `expected 200 but was 500`.

The body mismatch comes before the status mismatch in `mismatches` and in the description, as in the core's "Failures:" block (`2.1) has a matching body`, `2.2) has status code 200`).

**Deviation:** "the `GET /users/{id}` status changed to 500" covers `/users/99` too, so the missing-user interaction also fails (500 instead of 404). That makes 2 of 4 failures, not 1.

### S2.5 Simulator and release

The simulator's records and the release run's records match macOS debug, apart from the millisecond timings and the order described in S2.6. The same requests, state bodies, failure counts and mismatch texts.

### S2.6 Unstable order in the core's output

These differed between runs (macOS debug against release, and macOS against the simulator):

- **Array mismatches:** the two `$[0]`/`$[1]` mismatches of `a request for all users` (`.v2`) came as `$[1]; $[0]` in macOS debug and as `$[0]; $[1]` in macOS release and on the simulator. That applies to `InteractionResult.mismatches`, the description line and the core's Failures block.
- **Header lines:** the order of `"Location"` and `"Content-Type"` under "includes headers" in the output varies.
- **Stable:** the order of interactions, the first line, and each single-mismatch line.

**Consequences for the brief:**

- `renamedFieldFailsWithAUsefulMessage` can pin lines 1 and 2 exactly, as section 6.5 says. Line 2 is `a request for a user`, the first failing interaction in the file's order, and it has one mismatch.
- The `all users` line and its `mismatches` must be compared as a set, or by `contains`, never as an ordered list.
- Don't assert the order of header lines in `report.output`.

## S3: `fromProviderState` when the state-change reply lacks the key

**Command:** scenario `s3-v1-empty-state-reply`, which is the `.v1` provider with the state handler answering `200 {}` (it still adds the user, as id 42).

**Raw output:**
- The request log has `GET /users/1` where S2 has `GET /users/42`. Everything else is the same.
- The description:
  ```
  provider verification failed: 1 of 4 interactions failed
  - user-client: a request for a user (given a user exists): $ -> Actual map is missing the following keys: id, name; expected 200 but was 404
  ```

**Answer:**
- Without the key, the core uses the pact's example path `/users/1`. That user isn't in the store, so the request gets a 404 and the interaction fails.
- The error doesn't mention the missing `id` or the provider state, only the 404. The macOS-debug, release and simulator records are the same.

**For MR4 and MR5:**
- MR4 (`{}` for `"a user exists"`) fails with `$ -> Actual map is missing the following keys: id, name` and `expected 200 but was 404`, naming `a request for a user`.
- MR5 (nobody added) should give the same 404, since `/users/42` isn't in an empty store. I didn't run MR5; it isn't one of these spikes.

## B0: container runtime

**Commands on the Mac:**
- `command -v` for docker, container, colima, orb, podman, lima and tart;
- `docker version`, `docker context ls` and `docker info`;
- the Docker Desktop version from `Info.plist`;
- `sysctl -n kern.hv_support`.

On the VM: `tart list`, `tart get pactswift-runner-1`, and `tart exec pactswift-runner-1 sysctl -n kern.hv_support`, plus `sw_vers`, `hw.model`, the CPU name and `command -v docker`. All of these only read.

**Raw output:**
```
docker: /usr/local/bin/docker          (Docker Desktop.app 4.100.0, CLI 29.9.3)
container / colima / orb / podman / lima: none
docker version: Client 29.9.3; server: failed to connect to the docker API at unix://$HOME/.docker/run/docker.sock ... no such file or directory
docker context: desktop-linux * (Docker Desktop)
host kern.hv_support: 1
tart 2.42.0; VMs: pactswift-runner (stopped), pactswift-runner-1 (running, darwin, 4 CPU, 8192 MB)
VM: kern.hv_support = 0; macOS 27.2; VirtualMac2,1; "Apple M1 Pro (Virtual)"; docker: not installed
```

**Answer:**
- **The owner's Mac:** Docker Desktop 4.100.0 is installed, with the `desktop-linux` context, but it **wasn't running**. It would need starting (opening Docker Desktop) before B1. I didn't start it, since the brief asks only what exists.
- **The VM runner:** no hypervisor support inside (`kern.hv_support` = 0) and no Docker, as the brief expected. R3 isn't feasible.

**Deviations:**
- B1 and B2 weren't run, as the task said.
- B1 would need Docker Desktop started and the `pactfoundation/pact-broker` image pulled. Both are the owner's decision (open question 4).

## Files

- `local-ci/verifier-integration-spike/ClientSpike/`: the scratch package.
  - `Package.swift`
  - `Sources/UsersService/UsersService.swift`: the empty S1 module.
  - `Tests/UsersRoundTripTests/LinkTests.swift` (S1).
  - `SpikeServer.swift`, `SpikeProvider.swift` and `SpikeRoundTripTests.swift` (S2 and S3).
  - `UserClient` and `UserClientTests` are copies of the client package's.
- `local-ci/verifier-integration-spike/records/`: `s1-xcodebuild-list.txt`, and the four S2/S3 records per platform and configuration.
