// expect-error: used after consume
import PactFFI

@PactCoreActor
func addAfterStart() throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: "2.0.0-dev")
  let server = try handle.start(tls: false)
  try handle.add(
    InteractionPayload(
      description: "too late",
      request: RequestPayload(method: "GET", path: "/"),
      response: ResponsePayload(status: 200)
    )
  )
  _ = server.port
}
