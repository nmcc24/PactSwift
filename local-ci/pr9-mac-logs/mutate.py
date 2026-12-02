"""Mutation runner for PR 9 (section 18 step 4 of the brief, plus two extra).

Run from the PactSwift checkout: python3 -I <this> [ids...]. Each mutation edits the tree, runs
`swift test --filter 'PactFFITests|PactSwiftVerifierTests'`, records the failing tests, then reverts with
`git checkout -- .`. Package.swift's `.treatAllWarnings(as: .error)` is dropped during the run only, so a
mutation is judged by the tests, not by an unused-value warning.
"""
import json, os, re, subprocess, sys

VE = "Sources/PactFFI/VerifierExecutor.swift"
PLAN = "Sources/PactSwiftVerifier/Options+Plan.swift"
PV = "Sources/PactSwiftVerifier/ProviderVerifier.swift"
REPORT = "Sources/PactSwiftVerifier/VerificationReport.swift"
CSTR = "Sources/PactFFI/CString.swift"

M = {
  "M1": ("enable_pending always 0", ["brokerSendsTokenSelectorsPendingAndWIP"],
         [(VE, "enablePending ? 1 : 0, since", "0, since")]),
  "M2": ("day text via DateFormatter YYYY-MM-dd", ["wipDayUsesTheCalendarYear"],
         [(PLAN, """    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
    return "\\(zeroPadded(year, to: 4))-\\(zeroPadded(month, to: 2))-\\(zeroPadded(day, to: 2))"
""", """    let formatter = DateFormatter()
    formatter.dateFormat = "YYYY-MM-dd"
    formatter.timeZone = .current
    return formatter.string(from: date)
""")]),
  "M3": ("setProviderState body: false", ["stateChangeURL", "postsProviderStateChanges"],
         [(PLAN, "teardown: false, body: true))", "teardown: false, body: false))")]),
  "M4": ("coloured output on, output not stripped", ["outputHasNoEscapeCodes", "statusMismatchHasNoEscapeCodes"],
         [(PLAN, "calls.append(.setColouredOutput(false))", "calls.append(.setColouredOutput(true))"),
          (VE, "pactffi_verifier_output(handle, 1)", "pactffi_verifier_output(handle, 0)")]),
  "M4a": ("only pactffi_verifier_output(handle, 0) (no ANSI stripping)", [],
          [(VE, "pactffi_verifier_output(handle, 1)", "pactffi_verifier_output(handle, 0)")]),
  "M4b": ("only setColouredOutput(true) in plan()", [],
          [(PLAN, "calls.append(.setColouredOutput(false))", "calls.append(.setColouredOutput(true))")]),
  "M5": ("VerifierExecutor runs on PactCoreActor.queue (precondition moved with it)", ["mockServersRunDuringAVerification"],
         [(VE, "unsafe queue.asUnownedSerialExecutor()", "unsafe PactCoreActor.queue.asUnownedSerialExecutor()"),
          (VE, "dispatchPrecondition(condition: .onQueue(queue))", "dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))")]),
  "M6": ("drop .sortedKeys", ["jsonString", "brokerWithConsumerSelectors", "exactBrokerPlan"],
         [(PLAN, "encoder.outputFormatting = [.sortedKeys]", "encoder.outputFormatting = []")]),
  "M7": ("execute code 1 maps to success", ["failedVerificationThrowsWithTheMismatch", "bodyMismatchNamesThePath"],
         [(PV, "    case 1:\n", "    case 1:\n      return report\n")]),
  "M8": ("swap token and username in the broker call", ["brokerSendsTokenSelectorsPendingAndWIP"],
         [(VE, "handle, u, n, p, t, enablePending", "handle, u, t, p, n, enablePending")]),
  "M9": ("omit setConsumerFilters", ["filterConsumers", "filtersByConsumer"],
         [(PLAN, "if !consumers.isEmpty { calls.append(.setConsumerFilters(consumers)) }", "_ = consumers")]),
  "M10": ("NULL for empty arrays in withCStringArray", [],
          [(CSTR, "_ body: (UnsafePointer<UnsafePointer<CChar>?>, UInt16) throws(FFIError) -> R",
                  "_ body: (UnsafePointer<UnsafePointer<CChar>?>?, UInt16) throws(FFIError) -> R"),
           (CSTR, "  let copies = unsafe strings.map", "  if strings.isEmpty { return try unsafe body(nil, 0) }\n  let copies = unsafe strings.map")]),
  "M11": ("remove the Task.isCancelled check", ["cancelledBeforeStartThrowsCancelled"],
          [(PV, "    guard !Task.isCancelled else { throw .cancelled }\n", "")]),
  "M13": ("join filters with | without (?:)", ["filterStates"],
          [(PLAN, 'values.map { "(?:\\($0))" }.joined(separator: "|")', 'values.joined(separator: "|")')]),
  "M14": ("plan() accepts port 0", ["invalidOptionsThrowBeforeTheCore"],
          [(PLAN, "guard (1...65_535).contains(provider.port)", "guard (0...65_535).contains(provider.port)")]),
  "Xa": ("all verifications share one serial queue", ["parallelVerificationsAllPass"],
         [(VE, "  private let queue: DispatchSerialQueue\n",
               "  private let queue: DispatchSerialQueue\n  private static let shared = DispatchSerialQueue(label: \"pactswift.verifier.shared\", qos: .default, autoreleaseFrequency: .workItem)\n"),
          (VE, '    queue = DispatchSerialQueue(label: "pactswift.verifier", qos: .default, autoreleaseFrequency: .workItem)',
               "    queue = Self.shared")]),
  "Xb": ("remove the zero-interaction guard", ["wrongProviderNameFails"],
         [(REPORT, "passed = outcome.code == 0 && (decoded == nil || !results.isEmpty)", "passed = outcome.code == 0")]),
}

def display_names():
    """Maps each @Test("display name") to the name of the function under it."""
    found = {}
    for root, _, files in os.walk("Tests"):
        for f in files:
            if f.endswith(".swift"):
                text = open(os.path.join(root, f)).read()
                for d, fn in re.findall(r'@Test\("([^"]+)"[^)]*\)\s*(?:@\w+\s*)*func (\w+)', text):
                    found[d] = fn
    return found

def edit(path, old, new):
    s = open(path).read()
    n = s.count(old)
    if n != 1:
        raise SystemExit(f"{path}: expected one match, found {n}: {old!r}")
    open(path, "w").write(s.replace(old, new))

def run(mid, logdir):
    desc, expected, edits = M[mid]
    for path, old, new in edits:
        edit(path, old, new)
    edit("Package.swift", "  .treatAllWarnings(as: .error),", "")
    diff = subprocess.run(["git", "diff", "--", "Sources"], capture_output=True, text=True).stdout
    p = subprocess.run("swift test --filter 'PactFFITests|PactSwiftVerifierTests' 2>&1", shell=True,
                       capture_output=True, text=True, timeout=1200)
    out = p.stdout
    subprocess.run(["git", "checkout", "--", "."], check=True)
    open(os.path.join(logdir, f"mutation-{mid}.log"), "w").write(diff + "\n" + out)
    display = display_names()
    names = set(re.findall(r"Test (\w+)\(\) failed", out))
    names |= {display.get(d, d) for d in re.findall(r'Test "([^"]+)" failed', out)}
    names = sorted(names)
    build_failed = "error: Build failed" in out or "Compiling" in out and "error:" in out and "Test run" not in out
    crashed = bool(re.search(r"(Fatal error|Precondition failed|exited with signal|Exited with unexpected signal|signal code)", out))
    runs = re.findall(r"Test run with .*", out)
    res = {"id": mid, "mutation": desc, "expected": expected, "exit": p.returncode,
           "failed_tests": names, "missing_expected": [t for t in expected if t not in names],
           "build_failed": build_failed, "crashed": crashed, "runs": runs}
    return res

if __name__ == "__main__":
    logdir = sys.argv[1]
    ids = sys.argv[2:] or list(M)
    results = []
    for mid in ids:
        r = run(mid, logdir)
        results.append(r)
        print(json.dumps(r), flush=True)
    json.dump(results, open(os.path.join(logdir, "mutations.json"), "w"), indent=1)
