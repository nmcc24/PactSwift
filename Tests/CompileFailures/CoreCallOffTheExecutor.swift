// expect-error: global actor 'PactCoreActor'-isolated
import PactFFI

func writeOffTheExecutor() throws {
  try RunningServer.writePact(port: 1, to: "/tmp", overwrite: true)
}
