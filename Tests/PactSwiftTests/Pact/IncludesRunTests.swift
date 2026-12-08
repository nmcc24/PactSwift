import PactSwift
import Testing

private final class RunCounter {
  var value = 0
}

private func response(_ value: PactValue, description: String) -> Interaction {
  Interaction(description)
    .withRequest(method: .get, path: "/x")
    .willRespondWith(status: 200, body: ["status": value])
}

@Test(.timeLimit(.minutes(2))) func anIncludesExampleMissingAValueThrowsBeforeTheServerStarts() async throws {
  try await withTemporaryDirectory { directory in
    let interaction = response(.includes(["paid"], generate: "Order is open"), description: "an includes example")
    let ran = RunCounter()
    let error = await thrownPactError {
      try await makePact(directory).run(interaction) { _ in ran.value += 1 }
    }
    guard case .invalidInteraction? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    #expect(
      error?.description
        == "invalid interaction 'an includes example': response body: includes(_:combine:generate:): the example 'Order is open' does not contain 'paid', so the matcher would reject its own example"
    )
    #expect(ran.value == 0)
  }
}

/// With two values that hold a newline, no alternative leaves the rest of the example free of newlines, which the
/// `.` of `.*(a|b).*` does not match.
@Test(.timeLimit(.minutes(2))) func anOrIncludesValuesWithNewlinesThrow() async throws {
  try await withTemporaryDirectory { directory in
    let interaction = response(.includes(["a\nb", "c\nd"], combine: .or), description: "an or example")
    let ran = RunCounter()
    let error = await thrownPactError {
      try await makePact(directory).run(interaction) { _ in ran.value += 1 }
    }
    guard case .invalidInteraction(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let description = failure.interactionDescription
    let reason = failure.reason
    #expect(description == "an or example")
    #expect(reason.hasPrefix("response body: includes(_:combine:generate:): "), "\(reason)")
    // The no-match text, so this is a real no-match and not a definition that the core could not read.
    #expect(reason.contains("does not match the pattern"), "\(reason)")
    #expect(ran.value == 0)
  }
}

/// One value that holds a newline is the whole of the chosen alternative, so `.*` on both sides matches nothing, and
/// the core accepts the example. This runs through the core's own matcher, not a model of it.
@Test(.timeLimit(.minutes(2))) func anOrIncludesValueWithOneNewlineRunsAndWritesThePact() async throws {
  try await withTemporaryDirectory { directory in
    let interaction = response(.includes(["a\nb"], combine: .or), description: "an or newline example")
    let reply = try await makePact(directory).run(interaction) { server in
      try await call(server, "/x")
    }
    #expect(reply.status == 200)
    #expect(pactFileExists(in: directory, consumer: "web", provider: "users"))
  }
}
