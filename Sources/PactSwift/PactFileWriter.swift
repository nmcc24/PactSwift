internal import Foundation
internal import PactFFI

/// How `Pact.run` writes the pact file: it always merges with the file on disk.
///
/// The Pact core merges by description and provider-state names (a newer interaction without provider states
/// matches any older interaction with its description; see below), and the newer interaction replaces the older
/// one without a conflict (V4 merge). `merge` therefore keeps the other interactions on disk and replaces the
/// ones with the same description and provider-state names.
///
/// Within one process, `Pact.run` throws ``PactError/invalidInteraction(description:reason:)`` when a different
/// interaction reuses the description and provider-state names that an earlier run wrote to the same file. The
/// same description with other provider-state names is a separate interaction, and the file keeps both. An
/// interaction without provider states cannot share its description with one that has provider states: the
/// core's merge treats an interaction without provider states as the same as any interaction with its
/// description, so one of them would be lost depending on test order. `run` throws
/// ``PactError/invalidInteraction(description:reason:)`` for it in either order. It does so before it starts a mock
/// server, except when the pact directory was deleted since the earlier write or two runs overlap: those throw when
/// the write runs, after the test body.
/// Examples count too: an interaction built with an example made per call, such as `.like(UUID().uuidString)`,
/// differs on every call, so use a generator (`randomUUID()`) or a fixed example there. Across processes nothing
/// detects a reuse.
///
/// The pact file is `<consumer>-<provider>.json`, so within one process `run` throws
/// ``PactError/invalidPact(reason:)`` when two different pairs of names give the same file name in the same
/// directory (`a-b` with `c`, and `a` with `b-c`). Case is ignored on every volume, because the default macOS and
/// iOS volumes ignore it, so `Web` and `web` collide, and a case-sensitive volume gets a false positive. The
/// comparison lower-cases the file name; it is not full case folding, so a pair that a volume folds together
/// anyway (`ſ` and `s`) is not caught. As for the conflicts above, `run` normally throws before it starts a mock
/// server, and at the write, after the test body, when the pact directory was deleted or two runs overlap. Across
/// processes nothing detects a collision.
///
/// A pact file written by several processes that reuse a description, or reordered by hand or by another tool, with
/// several variants of one description (some with and some without provider states, or with different provider
/// states), can make the Pact core panic while it sorts the interactions to merge. The process's later mock servers
/// then fail to start. Delete such a file before the test run.
///
/// Several test processes can write one pact file at once: the Pact core (0.5.13, `pact_models` 1.3.17 or later)
/// holds the file lock from the read through the merged write, so no write is lost to a concurrent one. A
/// description reused across processes is still replaced silently, as above: `swift test --parallel` runs every
/// XCTest test in a process of its own, so the checks above do not fire between XCTest tests, and descriptions must be
/// unique.
/// `swift test` runs XCTest and Swift Testing in separate processes, and parallel testing (`swift test --parallel`,
/// or Xcode's) adds more. Because every run merges, an interaction that a test renames or removes stays in the file
/// until the pact directory is deleted. Delete it before the test run, in a scheme pre-action or a CI step, never from
/// a test: a test cannot tell whether another process of the same run has already written. On the iOS simulator, do
/// not use the temporary directory, which does not survive to the next run: a directory built from `#filePath` keeps
/// the file.
public enum WriteMode: Sendable, Hashable {
  /// Merges with the file on disk, as 1.x did by default. It is the only mode.
  case merge
}

/// How `Pact.run` writes the pact file. ``WriteMode/merge`` is the only mode.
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
      interactions: interactions
    )
  }

  /// Step 1 of `run`: the conflict check of `write`, before a server starts.
  func check(
    directory: URL,
    consumer: String,
    provider: String,
    interactions: [Interaction]
  ) async throws(PactError) {
    try await PactFileRegistry.shared.check(
      directory: directory,
      consumer: consumer,
      provider: provider,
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

  /// The consumer and provider that wrote each pact file, per canonical path with the file name in lower case: two
  /// pairs whose `<consumer>-<provider>.json` names are the same (`a-b` and `c`, or `a` and `b-c`) or differ only in
  /// case (the default file systems of macOS and iOS ignore case) would share one file.
  private var owners: [String: PactNames] = [:]

  private struct PactNames: Equatable {
    let consumer: String
    let provider: String
  }

  /// The path of a pact file as the errors show it.
  private static func shownPath(directory: URL, fileName: String) -> String {
    directory.path.utf8.last == UInt8(ascii: "/") ? directory.path + fileName : directory.path + "/" + fileName
  }

  private static func ownerKey(directory: URL, fileName: String) -> String {
    key(directory: directory, fileName: fileName.lowercased())
  }

  /// Throws when another consumer and provider already wrote to the file that these two name.
  private func checkOwner(
    directory: URL,
    consumer: String,
    provider: String,
    fileName: String
  ) throws(PactError) {
    let names = PactNames(consumer: consumer, provider: provider)
    guard let owner = owners[Self.ownerKey(directory: directory, fileName: fileName)], owner != names else { return }
    let ownerFile = "\(owner.consumer)-\(owner.provider).json"
    let caseOnly = ownerFile == fileName ? "" : " (file names are compared without regard to case)"
    throw .invalidPact(
      reason: "another test in this process already wrote the pact of consumer '\(owner.consumer)' and provider "
        + "'\(owner.provider)' to \(Self.shownPath(directory: directory, fileName: ownerFile)), which the consumer "
        + "'\(consumer)' and the provider '\(provider)' share, because the file is named "
        + "<consumer>-<provider>.json\(caseOnly); change a name so that the file names differ"
    )
  }

  /// The canonical key of a pact file.
  private static func key(directory: URL, fileName: String) -> String {
    directory.standardizedFileURL.resolvingSymlinksInPath().path + "/" + fileName
  }

  /// Throws when writing `interactions` would make the Pact core's merge lose an interaction that this process
  /// already wrote to the file, or keep one only because of test order. The core treats an interaction without
  /// provider states as the same as any interaction with its description (`V4Pact::merge`).
  private static func checkConflicts(
    _ interactions: [Interaction],
    against written: [InteractionKey: Interaction],
    shownPath: String
  ) throws(PactError) {
    for interaction in interactions {
      if let earlier = written[InteractionKey(interaction)] {
        guard earlier == interaction else {
          throw .invalidInteraction(
            description: interaction.description,
            reason: "another test in this process already wrote this description and these provider-state names to "
              + "\(shownPath) with a different "
              + "interaction; examples count too, so use a generator or a fixed example for values made per call"
          )
        }
        continue
      }
      let mixed = written.values.contains {
        $0.description == interaction.description && $0.states.isEmpty != interaction.states.isEmpty
      }
      if mixed {
        let earlierHas = interaction.states.isEmpty ? "with" : "without"
        throw .invalidInteraction(
          description: interaction.description,
          reason: "another test in this process already wrote this description \(earlierHas) provider states to "
            + "\(shownPath); the Pact core merges an interaction without provider states into any interaction with "
            + "its description, so one of them would be lost depending on test order; give the interaction without "
            + "provider states a description of its own"
        )
      }
    }
  }

  /// Step 1 of `run`: the conflict check of `write`, before a server starts. A directory that does not exist has no
  /// canonical path yet, so it is skipped here; `write` checks again once the directory exists.
  func check(directory: URL, consumer: String, provider: String, interactions: [Interaction]) throws(PactError) {
    let fileName = "\(consumer)-\(provider).json"
    guard FileManager.default.fileExists(atPath: directory.path) else { return }
    let shownPath = Self.shownPath(directory: directory, fileName: fileName)
    try checkOwner(directory: directory, consumer: consumer, provider: provider, fileName: fileName)
    let written = files[Self.key(directory: directory, fileName: fileName)] ?? [:]
    try Self.checkConflicts(interactions, against: written, shownPath: shownPath)
  }

  func write(
    port: UInt16,
    directory: URL,
    consumer: String,
    provider: String,
    interactions: [Interaction]
  ) throws(PactError) {
    let fileName = "\(consumer)-\(provider).json"
    let shownPath = Self.shownPath(directory: directory, fileName: fileName)

    // 1. The directory first: the canonical path of a missing directory differs from the one of an existing one.
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      throw .pactFileWriteFailed(path: shownPath, code: nil, message: String(describing: error))
    }

    // 2. The key.
    let key = Self.key(directory: directory, fileName: fileName)

    // 3. A conflict with what this process already wrote to the file. It stays authoritative: it is atomic with the
    // write, so it also catches two runs that both passed the check before their server started.
    try checkOwner(directory: directory, consumer: consumer, provider: provider, fileName: fileName)
    let written = files[key] ?? [:]
    try Self.checkConflicts(interactions, against: written, shownPath: shownPath)

    // 4. The write.
    do throws(FFIError) {
      try RunningServer.writePact(port: port, to: directory.path, overwrite: false)
    } catch {
      throw PactError(writeFailure: error, path: shownPath)
    }

    // 5. Only a successful write is recorded, so a failed write can be repeated with another interaction.
    var recorded = written
    for interaction in interactions { recorded[InteractionKey(interaction)] = interaction }
    files[key] = recorded
    owners[Self.ownerKey(directory: directory, fileName: fileName)] = PactNames(consumer: consumer, provider: provider)
  }
}
