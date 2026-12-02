import PactFFI
import Testing

@Test(.timeLimit(.minutes(2))) func linksThePinnedPactCore() {
  #expect(PactCore.version == "0.5.13")
}
