import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private typealias Options = ProviderVerifier.Options
private typealias Provider = ProviderVerifier.Provider

private func broker(
  url: String = "https://broker.url",
  auth: PactBroker.Authentication = .token(.init("test-token")),
  providerName: String = "API Provider Name",
  consumerTags: [VersionSelector]? = nil,
  includePending: Bool? = nil,
  includeWIP: WIPPacts? = nil,
  publishResults: PactBroker.VerificationResults? = nil
) throws -> PactBroker {
  PactBroker(
    url: try #require(URL(string: url)), auth: auth, providerName: providerName, consumerTags: consumerTags,
    includePending: includePending, includeWIP: includeWIP, publishResults: publishResults)
}

private func calls(_ options: Options) throws -> [VerifierCall] {
  try options.plan().calls
}

/// The reason of an `invalidOptions` error, or nil when the options are valid or fail otherwise.
private func rejection(_ options: Options) -> String? {
  do throws(ProviderVerifier.VerificationError) {
    _ = try options.plan()
    return nil
  } catch {
    guard case .invalidOptions(let reason) = error else { return nil }
    return reason
  }
}

private let directory = Options.PactsSource.directories(["/tmp/pacts"])
private let namedProvider = Provider(name: "API Provider", port: 8080)

private func isPublish(_ call: VerifierCall) -> Bool {
  if case .setPublishOptions = call { return true }
  return false
}

private func brokerCall(
  url: String = "https://broker.url", username: String? = nil, password: String? = nil, token: String? = nil,
  enablePending: Bool = false, since: String? = nil, providerTags: [String] = [], providerBranch: String? = nil,
  selectors: [String] = []
) -> VerifierCall {
  .brokerSourceWithSelectors(
    url: url, username: username, password: password, token: token, enablePending: enablePending,
    includeWIPPactsSince: since, providerTags: providerTags, providerBranch: providerBranch,
    consumerVersionSelectors: selectors, consumerVersionTags: [])
}

@Suite("ProviderVerifierOptions")
struct OptionsPlanTests {
  // MARK: - Provider, sources, filters and state changes

  @Test("testArgsWithConfiguredProvider")
  func providerURLAndPort() throws {
    let options = Options(
      provider: .init(name: "API Provider", url: try #require(URL(string: "https://localhost")) as URL, port: 1234),
      pactsSource: directory)
    let plan = try calls(options)
    #expect(plan.contains(.setProviderInfo(name: "API Provider", scheme: "https", host: "localhost", port: 1234, path: nil)))
  }

  @Test("testArgsWhenPactSourceIsDirectories")
  func directorySource() throws {
    let plan = try calls(Options(provider: namedProvider, pactsSource: directory))
    #expect(plan.contains(.setProviderInfo(name: "API Provider", scheme: nil, host: nil, port: 8080, path: nil)))
    #expect(plan.contains(.addDirectorySource("/tmp/pacts")))
  }

  @Test("testArgsWhenPactsSourceIsFiles")
  func fileSources() throws {
    let plan = try calls(
      Options(provider: .init(port: 8080), pactsSource: .files(["/tmp/pacts/one.json", "/tmp/pacts/two.json"])))
    #expect(plan.contains(.setProviderInfo(name: nil, scheme: nil, host: nil, port: 8080, path: nil)))
    #expect(plan.contains(.addFileSource("/tmp/pacts/one.json")))
    #expect(plan.contains(.addFileSource("/tmp/pacts/two.json")))
  }

  @Test("testArgsWhenPactsSourceIsURLs")
  func urlSource() throws {
    let url = try #require(URL(string: "http://some.url/file.json"))
    let plan = try calls(Options(provider: .init(port: 8080), pactsSource: .urls([url])))
    #expect(plan.contains(.setProviderInfo(name: nil, scheme: nil, host: nil, port: 8080, path: nil)))
    #expect(plan.contains(.urlSource(url: "http://some.url/file.json", username: nil, password: nil, token: nil)))
  }

  @Test("testArgsWithStateChangeURL")
  func stateChangeURL() throws {
    let options = Options(
      provider: namedProvider, pactsSource: directory,
      stateChangeURL: try #require(URL(string: "https://provider.url/stateChangeURL")) as URL)
    #expect(
      try calls(options).contains(.setProviderState(url: "https://provider.url/stateChangeURL", teardown: false, body: true)))
  }

  @Test("testArgsWithFilterProviderStates")
  func filterNoState() throws {
    let plan = try calls(Options(provider: namedProvider, pactsSource: directory, filter: .noState))
    #expect(plan.contains(.setFilterInfo(description: nil, state: nil, noState: true)))
  }

  @Test("testArgsWithFilterStates")
  func filterStates() throws {
    let plan = try calls(Options(provider: namedProvider, pactsSource: directory, filter: .states(["state A", "state B"])))
    #expect(plan.contains(.setFilterInfo(description: nil, state: "(?:state A)|(?:state B)", noState: false)))
    #expect(plan.filter { if case .setFilterInfo = $0 { true } else { false } }.count == 1)
  }

  @Test
  func filterOneStateIsPassedAsGiven() throws {
    let plan = try calls(Options(provider: namedProvider, pactsSource: directory, filter: .states(["state A"])))
    #expect(plan.contains(.setFilterInfo(description: nil, state: "state A", noState: false)))
  }

  @Test("testArgsWithFilterDescriptions")
  func filterDescriptions() throws {
    let plan = try calls(
      Options(provider: namedProvider, pactsSource: directory, filter: .descriptions(["A description", "B description"])))
    #expect(plan.contains(.setFilterInfo(description: "(?:A description)|(?:B description)", state: nil, noState: false)))
  }

  @Test("testArgsWithFilterConsumers")
  func filterConsumers() throws {
    let plan = try calls(
      Options(provider: namedProvider, pactsSource: directory, filter: .consumers(["Mobile Consumer", "Web Consumer"])))
    #expect(plan.contains(.setConsumerFilters(["Mobile Consumer", "Web Consumer"])))
  }

  // MARK: - Broker

  @Test("testArgsWithPactBrokerUsingToken")
  func brokerWithToken() throws {
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(try broker())))
    #expect(plan.contains(.setProviderInfo(name: "API Provider Name", scheme: nil, host: nil, port: 1234, path: nil)))
    #expect(plan.contains(brokerCall(token: "test-token")))
  }

  @Test("testArgsWithPactBrokerBasicAuth")
  func brokerWithBasicAuth() throws {
    let source = try broker(auth: .auth(.init(username: "test-user", password: "test-pass")))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(brokerCall(username: "test-user", password: "test-pass")))
  }

  @Test("testArgsPublishingVerification")
  func publishing() throws {
    let source = try broker(publishResults: .init(providerVersion: "test-998877", providerTags: ["test", "unit"]))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(.setPublishOptions(providerVersion: "test-998877", buildURL: nil, providerTags: ["test", "unit"], providerBranch: nil)))
    #expect(plan.contains(brokerCall(token: "test-token", providerTags: ["test", "unit"])))
  }

  @Test("testArgsPublishingVerificationWithoutTags")
  func publishingWithoutTags() throws {
    let source = try broker(publishResults: .init(providerVersion: "test-123456"))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(.setPublishOptions(providerVersion: "test-123456", buildURL: nil, providerTags: [], providerBranch: nil)))
    #expect(plan.contains(brokerCall(token: "test-token", providerTags: [])))
  }

  @Test
  func publishingWithBranchAndBuildURL() throws {
    let source = try broker(
      publishResults: .init(
        providerVersion: "1.2.3", providerTags: ["test"], providerBranch: "main",
        buildURL: try #require(URL(string: "https://ci/1")) as URL))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(.setPublishOptions(providerVersion: "1.2.3", buildURL: "https://ci/1", providerTags: ["test"], providerBranch: "main")))
    #expect(plan.contains(brokerCall(token: "test-token", providerTags: ["test"], providerBranch: "main")))
  }

  @Test("testArgsBrokerWithConsumerTags")
  func brokerWithConsumerSelectors() throws {
    let source = try broker(
      consumerTags: [
        VersionSelector(tag: "prod", fallbackTag: "main", latest: true, consumer: "Test-app"),
        VersionSelector(tag: "v2.3.5", fallbackTag: "prod", latest: false, consumer: "Web-app"),
      ])
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(
      plan.contains(
        brokerCall(
          token: "test-token",
          selectors: [
            #"{"consumer":"Test-app","fallbackTag":"main","latest":true,"tag":"prod"}"#,
            #"{"consumer":"Web-app","fallbackTag":"prod","latest":false,"tag":"v2.3.5"}"#,
          ])))
  }

  @Test("testArgsBrokerWithPendingPacts")
  func brokerWithPendingPacts() throws {
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(try broker(includePending: true))))
    #expect(plan.contains(brokerCall(token: "test-token", enablePending: true)))
  }

  @Test("testArgsBrokerDefaultsNotIncludePendingPacts")
  func brokerDefaultsToNoPendingPacts() throws {
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(try broker())))
    #expect(plan.contains(brokerCall(token: "test-token", enablePending: false)))
  }

  @Test("testArgsBrokerDefaltsNotIncludeWIPPacts")
  func brokerDefaultsToNoWIPPacts() throws {
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(try broker(includePending: false))))
    #expect(plan.contains(brokerCall(token: "test-token", enablePending: false, since: nil)))
  }

  @Test("testArgsBrokerIncludeWIPPacts")
  func brokerWithWIPPacts() throws {
    let source = try broker(includeWIP: WIPPacts(since: try localNoon(2024, 12, 30)))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(brokerCall(token: "test-token", enablePending: true, since: "2024-12-30")))
  }

  @Test
  func wipDayUsesTheCalendarYear() throws {
    // A week-based year ("YYYY") would give 2025 for this day.
    let source = try broker(includeWIP: WIPPacts(since: try localNoon(2024, 12, 30)))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(brokerCall(token: "test-token", enablePending: true, since: "2024-12-30")))
    #expect(!plan.contains(brokerCall(token: "test-token", enablePending: true, since: "2025-12-30")))
  }

  // MARK: - Exact plans

  @Test
  func exactFilePlan() throws {
    let options = Options(
      provider: .init(url: try #require(URL(string: "http://127.0.0.1")) as URL, port: 8080),
      pactsSource: .files(["/a.json", "/b.json"]))
    #expect(
      try calls(options) == [
        .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 8080, path: nil),
        .addFileSource("/a.json"),
        .addFileSource("/b.json"),
        .setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: 5000),
        .setColouredOutput(false),
      ])
  }

  @Test
  func exactBrokerPlan() throws {
    let source = try broker(
      consumerTags: [
        VersionSelector(tag: "prod", fallbackTag: "main", latest: true, consumer: "Test-app"),
        VersionSelector(tag: "v2.3.5", fallbackTag: "prod", latest: false, consumer: "Web-app"),
      ],
      includePending: true,
      includeWIP: WIPPacts(since: try localNoon(2024, 12, 30)),
      publishResults: .init(
        providerVersion: "1.2.3", providerTags: ["test"], providerBranch: "main",
        buildURL: try #require(URL(string: "https://ci/1")) as URL))
    let options = Options(
      provider: .init(url: try #require(URL(string: "http://127.0.0.1")) as URL, port: 8080),
      pactsSource: .broker(source),
      filter: .consumers(["Web"]),
      stateChangeURL: try #require(URL(string: "https://provider.url/stateChangeURL")) as URL)
    #expect(
      try calls(options) == [
        .setProviderInfo(name: "API Provider Name", scheme: "http", host: "127.0.0.1", port: 8080, path: nil),
        .brokerSourceWithSelectors(
          url: "https://broker.url", username: nil, password: nil, token: "test-token",
          enablePending: true, includeWIPPactsSince: "2024-12-30",
          providerTags: ["test"], providerBranch: "main",
          consumerVersionSelectors: [
            #"{"consumer":"Test-app","fallbackTag":"main","latest":true,"tag":"prod"}"#,
            #"{"consumer":"Web-app","fallbackTag":"prod","latest":false,"tag":"v2.3.5"}"#,
          ],
          consumerVersionTags: []),
        .setConsumerFilters(["Web"]),
        .setProviderState(url: "https://provider.url/stateChangeURL", teardown: false, body: true),
        .setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: 5000),
        .setPublishOptions(providerVersion: "1.2.3", buildURL: "https://ci/1", providerTags: ["test"], providerBranch: "main"),
        .setColouredOutput(false),
      ])
  }

  @Test
  func providerWithoutURL() throws {
    let plan = try calls(Options(provider: .init(port: 8080), pactsSource: .files(["/a.json"])))
    #expect(plan.first == .setProviderInfo(name: nil, scheme: nil, host: nil, port: 8080, path: nil))
  }

  @Test
  func providerURLWithABasePath() throws {
    let url = try #require(URL(string: "http://127.0.0.1:8080/api/v1"))
    let plan = try calls(Options(provider: .init(url: url, port: 8080), pactsSource: .files(["/a.json"])))
    #expect(plan.first == .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 8080, path: "/api/v1"))
  }

  @Test
  func requestTimeoutDefaultsToFiveSeconds() throws {
    let plan = try calls(Options(provider: .init(port: 8080), pactsSource: .files(["/a.json"])))
    #expect(plan.contains(.setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: 5000)))
  }

  @Test(arguments: [(Duration.milliseconds(1500), UInt64(1500)), (.seconds(2), 2000), (.milliseconds(1), 1)])
  func requestTimeoutIsInMilliseconds(_ timeout: Duration, _ milliseconds: UInt64) throws {
    let options = Options(provider: .init(port: 8080), pactsSource: .files(["/a.json"]), requestTimeout: timeout)
    #expect(
      try calls(options).contains(.setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: milliseconds)))
  }

  // MARK: - Validation

  @Test
  func rulePortOutOfRange() {
    for port in [0, 65_536, -1] {
      let options = Options(provider: .init(port: port), pactsSource: .files(["/a.json"]))
      #expect(rejection(options) == "the provider port \(port) is not in 1...65535")
    }
  }

  @Test
  func ruleSchemeIsHTTP() throws {
    let ftp = Options(
      provider: .init(url: try #require(URL(string: "ftp://127.0.0.1")) as URL, port: 8080), pactsSource: .files(["/a.json"]))
    #expect(rejection(ftp) == "the provider URL must use http or https, not ftp")
    let none = Options(
      provider: .init(url: try #require(URL(string: "127.0.0.1")) as URL, port: 8080), pactsSource: .files(["/a.json"]))
    #expect(rejection(none) == "the provider URL must use http or https, not no scheme")
  }

  @Test
  func ruleHostQueryAndFragment() throws {
    for text in ["http://[::1]", "http://127.0.0.1?x=1", "http://127.0.0.1#top"] {
      let options = Options(
        provider: .init(url: try #require(URL(string: text)) as URL, port: 8080), pactsSource: .files(["/a.json"]))
      #expect(
        rejection(options) == "the provider URL needs a host name or IPv4 address and no query or fragment: \(text)")
    }
  }

  @Test
  func ruleURLPortMatchesThePort() throws {
    let options = Options(
      provider: .init(url: try #require(URL(string: "http://127.0.0.1:9000")) as URL, port: 8080),
      pactsSource: .files(["/a.json"]))
    #expect(rejection(options) == "the provider URL's port 9000 differs from the provider port 8080")
  }

  @Test
  func ruleDirectoryNeedsAProviderName() {
    let options = Options(provider: .init(port: 8080), pactsSource: directory)
    #expect(
      rejection(options)
        == "verifying a directory needs Provider(name:): the Pact core verifies only the pacts for that provider")
  }

  @Test
  func ruleBrokerProviderName() throws {
    let differs = Options(provider: .init(name: "Other", port: 8080), pactsSource: .broker(try broker()))
    #expect(rejection(differs) == "the provider name Other differs from the broker's provider name API Provider Name")
    let empty = Options(provider: .init(port: 8080), pactsSource: .broker(try broker(providerName: "")))
    #expect(rejection(empty) == "the broker's provider name is empty")
    let same = Options(provider: .init(name: "API Provider Name", port: 8080), pactsSource: .broker(try broker()))
    #expect(rejection(same) == nil)
  }

  @Test
  func ruleSourcesAreNotEmpty() throws {
    func options(_ source: Options.PactsSource) -> Options { Options(provider: namedProvider, pactsSource: source) }
    #expect(rejection(options(.files([]))) == "the files source is empty")
    #expect(rejection(options(.files([""]))) == "the files source contains an empty path")
    #expect(rejection(options(.directories([]))) == "the directories source is empty")
    #expect(rejection(options(.directories(["/a", ""]))) == "the directories source contains an empty path")
    #expect(rejection(options(.urls([]))) == "the urls source is empty")
  }

  @Test
  func ruleFilterValuesAreNotEmpty() {
    for filter in [Options.FilterPacts.states([""]), .descriptions(["a", ""]), .consumers([""])] {
      let options = Options(provider: namedProvider, pactsSource: directory, filter: filter)
      #expect(rejection(options) == "a filter value is empty")
    }
    let emptyList = Options(provider: namedProvider, pactsSource: directory, filter: .states([]))
    #expect(rejection(emptyList) == nil)
  }

  @Test
  func ruleProviderVersionIsNotEmpty() throws {
    let source = try broker(publishResults: .init(providerVersion: ""))
    let options = Options(provider: .init(port: 8080), pactsSource: .broker(source))
    #expect(rejection(options) == "the provider version to publish is empty")
  }

  @Test
  func ruleRequestTimeoutIsAtLeastOneMillisecond() {
    for timeout in [Duration.zero, .microseconds(500)] {
      let options = Options(provider: .init(port: 8080), pactsSource: .files(["/a.json"]), requestTimeout: timeout)
      #expect(rejection(options) == "the request timeout must be at least 1 ms, got \(timeout)")
    }
  }

  @Test(arguments: [
    (Options(provider: .init(name: "", port: 8080), pactsSource: .files(["/a.json"])), "the provider name is empty"),
    (
      Options(
        provider: .init(port: 8080),
        pactsSource: .broker(
          PactBroker(
            url: URL(filePath: "/broker"), auth: .token(.init("t")), providerName: "P",
            publishResults: .init(providerVersion: "1", providerTags: ["", "x"])))),
      "a provider tag is empty"
    ),
    (
      Options(
        provider: .init(port: 8080),
        pactsSource: .broker(
          PactBroker(
            url: URL(filePath: "/broker"), auth: .token(.init("t")), providerName: "P",
            publishResults: .init(providerVersion: "1", providerBranch: "")))),
      "the provider branch is empty"
    ),
  ])
  func emptyValuesTheCoreWouldDropAreRejected(_ options: ProviderVerifier.Options, _ reason: String) {
    #expect(rejection(options) == reason)
  }
}
