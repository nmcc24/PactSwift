import Testing

@testable import PactFFI

struct LogLevelCase: Sendable, CustomTestStringConvertible {
  let environment: [String: String]
  let expected: LogLevel
  var testDescription: String { "\(environment) gives \(expected)" }
}

private let logLevelCases: [LogLevelCase] = [
  LogLevelCase(environment: [:], expected: .error),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "trace"], expected: .trace),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "debug"], expected: .debug),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "info"], expected: .info),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "warn"], expected: .warn),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "warning"], expected: .warn),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "error"], expected: .error),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "off"], expected: .off),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "DEBUG"], expected: .debug),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "verbose"], expected: .error),
  LogLevelCase(environment: ["PACT_ENABLE_LOGGING": "all"], expected: .debug),
  LogLevelCase(environment: ["PACT_LOG_LEVEL": "off", "PACT_ENABLE_LOGGING": "all"], expected: .off),
]

@Test(.timeLimit(.minutes(2)), arguments: logLevelCases)
func levelFromEnvironment(_ row: LogLevelCase) {
  #expect(PactLogging.level(from: row.environment) == row.expected)
}

@Test(.timeLimit(.minutes(2))) func bootstrapAttachesTheSink() {
  PactLogging.bootstrap()
  let installation = PactLogging.installation
  #expect(installation.sinkStatus == 0)
  #expect(installation.bufferStatus == 0)
  // Nothing in this package installs another logger. A -1 here would make the start-reason checks vacuous.
  #expect(installation.applyStatus == 0)
}
