internal import Foundation
internal import PactFFI

/// What happens to a pact file that already exists.
///
/// The Pact core merges by description and provider-state names, and the newer interaction replaces the older
/// one without a conflict (V4 merge). `merge` therefore keeps the other interactions on disk and replaces the
/// ones with the same description and provider-state names.
///
/// Within one process, `Pact.run` throws ``PactError/invalidInteraction(description:reason:)`` when a different
/// interaction reuses the description and provider-state names that an earlier run wrote to the same file. The
/// same description with other provider-state names is a separate interaction, and the file keeps both, with one
/// exception that nothing detects: the core's merge treats an interaction without provider states as the same as
/// any interaction with its description, so it can replace one that has provider states. Give an interaction
/// without provider states a description of its own. Examples
/// count too: an interaction built with an example made per call, such as `.like(UUID().uuidString)`, differs on
/// every call, so use a generator (`randomUUID()`) or a fixed example there. Across processes nothing detects a
/// reuse.
public enum WriteMode: Sendable, Hashable {
  /// Merges with the file on disk, as 1.x did. An interaction that a test renames or removes stays in the file
  /// until the pact directory is deleted, so delete it before the test run.
  case merge
  /// Replaces the file on the first successful write of the process, then merges. With several test
  /// processes (`swift test --parallel`) each process resets once: use `merge` there and delete the pact
  /// directory before the test run. The reset is the first successful write of the process to the file in any
  /// mode: after a `merge` write to the same file, a later `resetOnFirstWrite` merges too.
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

/// Serialises the writes of the process and remembers what each pact file got. It is isolated to the Pact core's
/// executor, where the write runs, so each write is atomic with its bookkeeping (no `await` inside).
@PactCoreActor
final class PactFileRegistry {
  static let shared = PactFileRegistry()

  /// Per canonical pact file path, in this process.
  private var files: [String: [InteractionKey: Interaction]] = [:]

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
          reason: "another test in this process already wrote this description and these provider-state names to "
            + "\(shownPath) with a different "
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
