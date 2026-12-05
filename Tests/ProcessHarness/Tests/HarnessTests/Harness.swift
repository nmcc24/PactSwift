import Foundation
import PactSwift

/// The writers' shared code. Each writer is one test function, and each makes `runsPerWriter` runs, each with an
/// interaction of its own, into one pact file.
///
/// What keeps the processes from losing each other's interactions is the Pact core: it locks the pact file from the
/// read through the merged write (`pact_models` 1.3.17 or later; `libpact_ffi` 0.5.14 pins 1.3.18, and 0.5.12 has
/// 1.3.16, which loses updates). Scripts/check-parallel-processes fails if an interaction is lost, and if no two
/// processes wrote in the same period.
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

  /// Leaves `output/runs/<session>/<writer>.<pid>`, with the time the writer started and finished writing (seconds
  /// since 1970), so the script can check that every writer ran, how many processes they ran in, and how many wrote
  /// at the same time.
  static func mark(_ writer: String, session: String, from start: Date, to end: Date) throws {
    let runs = output.appending(path: "runs/\(session)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: runs, withIntermediateDirectories: true)
    let marker = runs.appending(path: "\(writer).\(ProcessInfo.processInfo.processIdentifier)")
    let times = "\(start.timeIntervalSince1970) \(end.timeIntervalSince1970)"
    try Data(times.utf8).write(to: marker)
  }

  static func write(_ writer: String) async throws {
    let current = try session()
    let start = Date()
    let pact = Pact(consumer: "harness", provider: "api", directory: pacts)
    for run in 1...runsPerWriter {
      let path = "/\(writer)/\(run)"
      let interaction = Interaction("\(current) \(writer) run \(run)")
        .withRequest(method: .get, path: .string(path))
        .willRespondWith(status: 200)
      try await pact.run(interaction) { server in
        let (_, response) = try await URLSession.shared.data(from: server.baseURL.appending(path: path))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
      }
    }
    try mark(writer, session: current, from: start, to: Date())
  }
}
