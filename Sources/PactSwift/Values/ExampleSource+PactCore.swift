internal import PactFFI

extension ExampleSource {
  /// The source `Pact.run` uses: random values, and regex examples and regex checks from the Pact core. It installs
  /// the core's logger first, so nothing the core logs in step 1 of `run` is lost.
  static func pactCore() -> ExampleSource {
    PactLogging.bootstrap()
    return ExampleSource(
      regexExample: { pattern in
        switch RegexExample.example(matching: pattern) {
        case .success(let text):
          return .success(text)
        case .failure(.containsNUL):
          return .failure(.refusedBeforeTheCore(reason: "the pattern contains a NUL character"))
        case .failure(.mayProduceNUL):
          return .failure(
            .refusedBeforeTheCore(
              reason: "the pattern '\(pattern)' can produce a NUL character, which would abort the Pact core"))
        case .failure(.rejected(let message)):
          return .failure(.unavailable(reason: message))
        }
      },
      regexMatcherCheck: { pattern, example in
        switch RegexMatcherCheck.failure(pattern: pattern, example: example) {
        case nil:
          return nil
        case .containsNUL:
          return .containsNUL("the pattern or the example contains a NUL character")
        case .invalidPattern(let message):
          return .invalidPattern("the pattern '\(pattern)' is not valid in the Pact core: \(message)")
        case .noMatch:
          return .noMatch(
            "the example '\(example)' does not match the pattern '\(pattern)'; the Pact core matches the whole value")
        case .unexpected(let message):
          // The core's panic guard answers with this text when Oniguruma gives up, for example at its retry limit.
          let hint =
            message.contains("function panicked") ? " (the pattern may backtrack too much for this example)" : ""
          return .unexpected("internal error in the Pact core's regex check: \(message)" + hint)
        }
      })
  }
}
