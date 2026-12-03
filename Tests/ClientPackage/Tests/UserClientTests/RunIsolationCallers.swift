import Foundation
import PactSwift

// Compile-only: never called. This package builds without PactSwift's upcoming-feature flags, as an app does, so these
// are the calls a client's isolated code makes: `run` from the main actor and from an actor, with a body that touches
// the caller's state. If `run`'s signature stopped following its caller's isolation, this package would not compile.

@MainActor final class MainActorCaller {
  var count = 0

  func variadic(_ pact: Pact, _ interaction: Interaction) async throws {
    try await pact.run(interaction) { _ in self.count += 1 }
  }

  func array(_ pact: Pact, _ interaction: Interaction) async throws {
    try await pact.run([interaction], body: { _ in self.count += 1 })
  }

  @available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
  func completion(_ pact: Pact, _ interaction: Interaction) async throws {
    try await pact.run(interaction) { _, done in
      self.count += 1
      done()
    }
  }
}

actor ActorCaller {
  var count = 0

  func variadic(_ pact: Pact, _ interaction: Interaction) async throws {
    try await pact.run(interaction) { _ in self.count += 1 }
  }

  func array(_ pact: Pact, _ interaction: Interaction) async throws {
    try await pact.run([interaction], body: { _ in self.count += 1 })
  }

  @available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
  func completion(_ pact: Pact, _ interaction: Interaction) async throws {
    try await pact.run(interaction) { _, done in
      self.count += 1
      done()
    }
  }
}
