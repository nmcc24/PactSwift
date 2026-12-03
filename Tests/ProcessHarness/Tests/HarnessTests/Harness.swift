import Foundation
import PactSwift

/// The writers' shared code. Each writer is one test function, and each makes `runsPerWriter` runs per write mode,
/// each with an interaction of its own, into one pact file per mode.
enum Harness {
  static let runsPerWriter = 5

  /// `Tests/ProcessHarness/output`, built from this file's path. That is what the README advises for the iOS
  /// simulator, whose temporary directory does not survive the run.
  static let output = URL(filePath: #filePath)
    .deletingLastPathComponent()  // HarnessTests
    .deletingLastPathComponent()  // Tests
    .deletingLastPathComponent()  // ProcessHarness
    .appending(path: "output", directoryHint: .isDirectory)
  static let pacts = output.appending(path: "pacts", directoryHint: .isDirectory)

  /// Every write mode a client can pick, one pact file each. The switch has no `default`: a new or restored mode
  /// does not compile until it is named here. Add it to `everyMode`, and its file to Scripts/check-parallel-processes.
  static func consumer(for mode: WriteMode) -> String {
    switch mode {
    case .merge: "harness-merge"
    case .resetOnFirstWrite: "harness-reset"
    }
  }

  static let everyMode: [WriteMode] = [.merge, .resetOnFirstWrite]

  /// The one place that builds a `Pact`.
  static func pact(for mode: WriteMode) -> Pact {
    Pact(consumer: consumer(for: mode), provider: "api", writer: PactFileWriter(mode: mode), directory: pacts)
  }

  struct NoSession: Error, CustomStringConvertible {
    var description: String {
      "PACTSWIFT_HARNESS_SESSION is not set: run Scripts/check-parallel-processes, which sets it per session"
    }
  }

  static func session() throws -> String {
    guard let session = ProcessInfo.processInfo.environment["PACTSWIFT_HARNESS_SESSION"], !session.isEmpty else {
      throw NoSession()
    }
    return session
  }

  /// Leaves `output/runs/<session>/<writer>.<pid>`, so the script can check that every writer ran and how many
  /// processes they ran in.
  static func mark(_ writer: String, session: String) throws {
    let runs = output.appending(path: "runs/\(session)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
    let marker = runs.appending(path: "\(writer).\(ProcessInfo.processInfo.processIdentifier)")
    try Data().write(to: marker)
  }

  static func write(_ writer: String) async throws {
    let current = try session()
    try mark(writer, session: current)
    for mode in everyMode {
      let modePact = pact(for: mode)
      for run in 1...runsPerWriter {
        let path = "/\(writer)/\(run)"
        let interaction = Interaction("\(current) \(writer) run \(run)")
          .withRequest(method: .get, path: .string(path))
          .willRespondWith(status: 200)
        try await modePact.run(interaction) { server in
          let (_, response) = try await URLSession.shared.data(from: server.baseURL.appending(path: path))
          guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        }
      }
    }
  }
}
