import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

@Suite("WIPPacts", .timeLimit(.minutes(1)))
struct WIPPactsTests {
  @Test("testWIPPactsInitializesWithDate")
  func sinceDateIsSentAsADay() throws {
    let broker = PactBroker(
      url: try #require(URL(string: "https://broker.url")), auth: .token(.init("t")), providerName: "P",
      providerBranch: "main", includeWIP: PactBroker.WIPPacts(since: try localNoon(2024, 6, 9)))
    let calls = try ProviderVerifier.Options(provider: .init(port: 1234), pactsSource: .broker(broker)).plan().calls
    var days: [String?] = []
    for call in calls {
      if case .brokerSourceWithSelectors(_, _, _, _, _, let since, _, _, _, _) = call { days.append(since) }
    }
    #expect(days == ["2024-06-09"])
  }
}
