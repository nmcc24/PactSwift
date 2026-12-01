// expect-error: (non|Non)-(S|s)endable
import PactFFI

func handleOffTheExecutor() async throws {
  let handle = try await PactHandle(consumer: "web", provider: "users", pactSwiftVersion: "2.0.0-dev")
  _ = consume handle
}
