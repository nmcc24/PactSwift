"""Mutation runner for the client package's round-trip tests. Run from the repository root:
python3 -I mutate.py <logdir> [ids...]. Each mutation edits the tree, runs the client package's tests (macOS, debug)
or the given CI steps, records the result, then reverts with `git checkout -- .`."""
import json, os, re, subprocess, sys

SV = "Tests/ClientPackage/Sources/UsersProvider/UsersService.swift"
CT = "Tests/ClientPackage/Tests/UsersRoundTripTests/UsersContract.swift"
PH = "Tests/ClientPackage/Tests/UsersRoundTripTests/ProviderHarness.swift"
RT = "Tests/ClientPackage/Tests/UsersRoundTripTests/RoundTripTests.swift"
BC = "Tests/ClientPackage/Tests/UsersRoundTripTests/BreakingChangeTests.swift"
PKG = "Tests/ClientPackage/Package.swift"
VERIFY = "        let report = try await ProviderVerifier().verify(options: options(for: server, directory: directory))\n"
MARY = '        body: ["id": .integerLike(1), "name": .like("Mary")]\n      )\n    let user'

M = {
 "MR1": ("UsersService .v1 encodes fullName", "mac", [(SV, "case .v1: try container.encode(record.name, forKey: .name)", "case .v1: try container.encode(record.name, forKey: .fullName)")]),
 "MR2": ("writePact returns without calling run", "mac", [(CT, '    let mary = Interaction("a request for a user")', '    _ = pact\n    return directory.appending(path: fileName)\n    let mary = Interaction("a request for a user")')]),
 "MR3": ("round-trip test verifies before writePact", "mac", [(RT, "      _ = try await UsersContract.writePact(into: directory)\n      try await withProvider(release: .v1) { server, log in\n" + VERIFY, "      try await withProvider(release: .v1) { server, log in\n" + VERIFY + "        _ = try await UsersContract.writePact(into: directory)\n")]),
 "MR4": ("state handler answers {} for a user exists (still adds the user)", "mac", [(PH, "    return .json(200, StateReply(id: user.id))", "    _ = user\n    return .json(200, [String: String]())")]),
 "MR5": ("default harness seeds no user (seedUser: false)", "mac", [(PH, "  seedUser: Bool = true,", "  seedUser: Bool = false,")]),
 "MR6": ("consumer id .integerLike(1) -> .equalTo(1)", "mac", [(CT, MARY, MARY.replace(".integerLike(1)", ".equalTo(1)"))]),
 "MR7": ("BreakingChangeTests uses .v1", "mac", [(BC, "withProvider(release: .v2)", "withProvider(release: .v1)")]),
 "MR8": ("harness provider name user", "mac", [(PH, 'provider: .init(name: "users",', 'provider: .init(name: "user",')]),
 "MR9": ("UsersService drops email", "mac", [(SV, "      try container.encode(record.email, forKey: .email)\n", "")]),
 "MR10": ("sim lines with -skip-testing:UsersRoundTripTests", "sim:-skip-testing:UsersRoundTripTests", []),
 "MR11": ("UsersProvider library product, no scheme change", "device+sim", [(PKG, '  products: [.library(name: "UserClient", targets: ["UserClient"])],', '  products: [\n    .library(name: "UserClient", targets: ["UserClient"]),\n    .library(name: "UsersProvider", targets: ["UsersProvider"]),\n  ],')]),
 "MR12": ("Location /people/<id>", "mac", [(SV, 'headers: ["Location": "/users/\\(record.id)"]', 'headers: ["Location": "/people/\\(record.id)"]')]),
 "MR13": ("POST /users answers 200", "mac", [(SV, "return .json(201, Body(", "return .json(200, Body(")]),
 "MR14": ("two users exist seeds nobody", "mac", [(PH, '    for name in ["Ann", "Joe"] {', '    for name in [String]() {')]),
 "MR15": ("options without stateChangeURL", "mac", [(PH, '    stateChangeURL: server.baseURL.appending(path: "_pact/provider-states"),\n', "")]),
 "MR16": ("interaction 1 name plain \"Mary\"", "mac", [(CT, MARY, MARY.replace('.like("Mary")', '"Mary"'))]),
 "MR17": ("state handler seeds X, ignoring params[name]", "mac", [(PH, "let user = await store.add(name: name, email:", 'let user = await store.add(name: "X", email:')]),
 "MR18": ("a deliberately failing #expect in RoundTripTests, sim lines", "sim", [(RT, "      #expect(file.consumer.name == \"user-client\")\n", "      #expect(file.consumer.name == \"user-client\")\n      #expect(Bool(false), \"deliberate failure\")\n")]),
}

def edit(path, old, new):
    s = open(path).read()
    if s.count(old) != 1:
        raise SystemExit(f"{path}: expected one match, found {s.count(old)}: {old!r}")
    open(path, "w").write(s.replace(old, new))

def strip(s):
    return re.sub(r"\x1b\[[0-9;]*m", "", s)

def run(mid, logdir):
    desc, how, edits = M[mid]
    for path, old, new in edits:
        edit(path, old, new)
    diff = subprocess.run(["git", "diff"], capture_output=True, text=True).stdout
    res = {"id": mid, "mutation": desc}
    out = ""
    try:
        if how == "mac":
            p = subprocess.run("swift test --package-path Tests/ClientPackage --disable-testable-imports 2>&1", shell=True,
                               capture_output=True, text=True, timeout=1500)
            out = strip(p.stdout)
            res["exit"] = p.returncode
            res["failed_tests"] = sorted(set(re.findall(r"Test (\w+)\(\) failed", out)))
            res["issues"] = sorted(set(l.strip() for l in out.split("\n") if "recorded an issue" in l or l.strip().startswith("􀄵") or "Expectation failed" in l))
            res["runs"] = re.findall(r"Test run with .*", out)
            res["build_failed"] = "error: Build failed" in out or "Compiling" in out and "error:" in out and "Test run" not in out
        else:
            steps = []
            if "device" in how: steps.append("device_step")
            if "sim" in how:
                extra = how.split(":", 1)[1] if ":" in how else ""
                steps.append(f"EXTRA='{extra}' sim_step")
            for step in steps:
                p = subprocess.run(f"bash -c 'source {os.environ['RA']}/client-steps.sh; {step}' 2>&1", shell=True,
                                   capture_output=True, text=True, timeout=1800)
                o = strip(p.stdout)
                out += f"\n===== {step} exit {p.returncode}\n" + o
                res[f"{step.split()[-1]}_exit"] = p.returncode
                res[f"{step.split()[-1]}_lines"] = [l for l in o.split("\n") if re.search(r"error|Expected test targets|Simulator tests|Swift Testing run|Failed:|no Swift Testing run|failed", l) and "IDERunDestination" not in l][:15]
    finally:
        subprocess.run(["git", "checkout", "--", "."], check=True)
    open(os.path.join(logdir, f"mutation-{mid}.log"), "w").write(diff + "\n" + out)
    return res

if __name__ == "__main__":
    logdir = sys.argv[1]
    ids = sys.argv[2:] or list(M)
    results = []
    for mid in ids:
        r = run(mid, logdir)
        results.append(r)
        print(json.dumps(r), flush=True)
    json.dump(results, open(os.path.join(logdir, "mutations-" + "-".join(ids if len(ids) < 4 else ["all"]) + ".json"), "w"), indent=1)
