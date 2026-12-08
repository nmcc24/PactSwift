import Foundation
import PactFFI

/// Writes the pact file of a run, and checks it for conflicts first.
struct PactFileWriter: Sendable, Hashable {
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
    throw .invalidPact(.init(
      reason: "another test in this process already wrote the pact of consumer '\(owner.consumer)' and provider "
        + "'\(owner.provider)' to \(Self.shownPath(directory: directory, fileName: ownerFile)), which the consumer "
        + "'\(consumer)' and the provider '\(provider)' share, because the file is named "
        + "<consumer>-<provider>.json\(caseOnly); change a name so that the file names differ"
    ))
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
          throw .invalidInteraction(.init(
            interactionDescription: interaction.description,
            reason: "another test in this process already wrote this description and these provider-state names to "
              + "\(shownPath) with a different "
              + "interaction; examples count too, so use a generator or a fixed example for values made per call"
          ))
        }
        continue
      }
      let mixed = written.values.contains {
        $0.description == interaction.description && $0.states.isEmpty != interaction.states.isEmpty
      }
      if mixed {
        let earlierHas = interaction.states.isEmpty ? "with" : "without"
        throw .invalidInteraction(.init(
          interactionDescription: interaction.description,
          reason: "another test in this process already wrote this description \(earlierHas) provider states to "
            + "\(shownPath); the Pact core merges an interaction without provider states into any interaction with "
            + "its description, so one of them would be lost depending on test order; give the interaction without "
            + "provider states a description of its own"
        ))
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
      throw .pactFileWriteFailed(.init(path: shownPath, code: nil, message: String(describing: error)))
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
      try RunningServer.writePact(port: port, to: directory.path)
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
