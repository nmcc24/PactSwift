internal import Foundation
internal import PactFFI

/// What happens to a pact file that already exists.
///
/// The Pact core merges by description and provider-state names, and the newer interaction replaces the older
/// one without a conflict (V4 merge). `merge` therefore keeps the other interactions on disk and replaces the
/// ones with the same description and provider-state names. Within one process, `Pact.run` throws
/// ``PactError/invalidInteraction(description:reason:)`` when a different interaction reuses a description that
/// an earlier run wrote to the same file. Examples count too: an interaction built with an example made per call,
/// such as `.like(UUID().uuidString)`, differs on every call, so use a generator (`randomUUID()`) or a fixed
/// example there. Across processes nothing detects it.
public enum WriteMode: Sendable, Hashable {
  /// Merges with the file on disk, as 1.x did.
  case merge
  /// Replaces the file on the first successful write of the process, then merges. With several test
  /// processes (`swift test --parallel`) each process resets once: use `merge` there and delete the pact
  /// directory before the test run.
  case resetOnFirstWrite
}

/// How `Pact.run` writes the pact file. There is no default mode: the choice decides whether stale
/// interactions survive.
public struct PactFileWriter: Sendable, Hashable {
  public let mode: WriteMode

  public init(mode: WriteMode) {
    self.mode = mode
  }

  func write(
    port: UInt16,
    directory: URL,
    consumer: String,
    provider: String,
    interactions: [Interaction]
  ) async throws(PactError) {
    try await PactFileRegistry.shared.write(
      port: port,
      directory: directory,
      consumer: consumer,
      provider: provider,
      mode: mode,
      interactions: interactions
    )
  }
}

/// The core's merge key.
struct InteractionKey: Hashable {
  let description: String
  let stateNames: [String]

  init(_ interaction: Interaction) {
    description = interaction.description
    stateNames = interaction.states.map(\.name)
  }
}

/// Serialises the writes of the process and remembers what each pact file got. It receives only a port, never
/// the noncopyable server, which the caller keeps alive until `write` returns.
actor PactFileRegistry {
  static let shared = PactFileRegistry()

  /// Per canonical pact file path, in this process.
  private var files: [String: [InteractionKey: Interaction]] = [:]

  /// Synchronous inside the actor (no `await`), so each write is atomic with its bookkeeping.
  func write(
    port: UInt16,
    directory: URL,
    consumer: String,
    provider: String,
    mode: WriteMode,
    interactions: [Interaction]
  ) throws(PactError) {
    let fileName = "\(consumer)-\(provider).json"
    let shownPath = directory.path + "/" + fileName

    // 1. The directory first: the canonical path of a missing directory differs from the one of an existing one.
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      throw .pactFileWriteFailed(path: shownPath, code: nil, message: String(describing: error))
    }

    // 2. The key.
    let key = directory.standardizedFileURL.resolvingSymlinksInPath().path + "/" + fileName

    // 3. A different interaction under a description this process already wrote to the file.
    let written = files[key] ?? [:]
    for interaction in interactions {
      if let earlier = written[InteractionKey(interaction)], earlier != interaction {
        throw .invalidInteraction(
          description: interaction.description,
          reason: "another test in this process already wrote this description to \(shownPath) with a different "
            + "interaction; examples count too, so use a generator or a fixed example for values made per call"
        )
      }
    }

    // 4. The first reset of the process replaces the file.
    let overwrite = mode == .resetOnFirstWrite && files[key] == nil

    // 5. The write.
    do throws(FFIError) {
      try RunningServer.writePact(port: port, to: directory.path, overwrite: overwrite)
    } catch {
      throw PactError(writeFailure: error, path: shownPath)
    }

    // 6. Only a successful write is recorded, so a failed first reset resets again.
    var recorded = written
    for interaction in interactions { recorded[InteractionKey(interaction)] = interaction }
    files[key] = recorded
  }
}
