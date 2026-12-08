import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private typealias Options = ProviderVerifier.Options
private typealias Provider = ProviderVerifier.Provider

private func broker(
  url: String = "https://broker.url",
  auth: PactBroker.Authentication? = .token(.init("test-token")),
  providerName: String = "API Provider Name",
  providerBranch: String? = nil,
  providerTags: [String] = [],
  consumerVersionSelectors: [PactBroker.ConsumerVersionSelector] = [],
  includePending: Bool = false,
  includeWIP: PactBroker.WIPPacts? = nil,
  publishResults: PactBroker.VerificationResults? = nil
) throws -> PactBroker {
  // The package initialiser: the public one with provider tags is deprecated, and warnings are errors.
  PactBroker(
    withProviderTags: providerTags, url: try #require(URL(string: url)), auth: auth, providerName: providerName,
    providerBranch: providerBranch, consumerVersionSelectors: consumerVersionSelectors, includePending: includePending,
    includeWIP: includeWIP, publishResults: publishResults)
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
    guard case .invalidOptions(let invalid) = error else { return nil }
    return invalid.reason
  }
}

/// Records an issue when `reason` repeats a part of `url`: its scheme (unless it is `http` or `https`, which the
/// messages name as the right ones), user name, password, host, port, path, query or fragment. A part shorter than
/// three characters is not checked, because it can occur in any text.
private func expectNoURLText(_ reason: String, from url: URL, sourceLocation: SourceLocation = #_sourceLocation) {
  var parts: [String] = []
  if let scheme = url.scheme, scheme != "http", scheme != "https" { parts.append(scheme) }
  parts.append(contentsOf: [
    url.user(percentEncoded: true), url.password(percentEncoded: true), url.host(percentEncoded: true),
    url.port.map(String.init), url.path(percentEncoded: true), url.query(percentEncoded: true),
    url.fragment(percentEncoded: true),
  ].compactMap { $0 })
  for part in parts where part.count >= 3 {
    #expect(!reason.contains(part), "the reason repeats '\(part)': \(reason)", sourceLocation: sourceLocation)
  }
}

private let directory = Options.PactsSource.directories([URL(filePath: "/tmp/pacts", directoryHint: .isDirectory)])
private let namedProvider = Provider(name: "API Provider", port: 8080)
private let webBroker = URL(string: "https://broker.url")!

private func brokerCall(
  url: String = "https://broker.url", username: String? = nil, password: String? = nil, token: String? = nil,
  enablePending: Bool = false, since: String? = nil, providerTags: [String] = [], providerBranch: String? = nil,
  selectors: [String] = []
) -> VerifierCall {
  .brokerSourceWithSelectors(
    url: url, username: username, password: password.map(Redacted.init), token: token.map(Redacted.init),
    enablePending: enablePending,
    includeWIPPactsSince: since, providerTags: providerTags, providerBranch: providerBranch,
    consumerVersionSelectors: selectors, consumerVersionTags: [])
}

/// Each selector value that must not be empty or blank, as (kind, value, reason), with an empty and a blank value.
private let blankSelectorRows: [(String, String, String)] = [
  ("branch", "the branch name is empty or blank"),
  ("deployed", "the environment name is empty or blank"),
  ("released", "the environment name is empty or blank"),
  ("consumer", "the consumer name is empty or blank"),
].flatMap { (row: (String, String)) -> [(String, String, String)] in
  ["", "  "].map { (row.0, $0, row.1) }
}

/// Options with `urls` as the `kind` source (`directories` or `files`).
private func sourceOptions(_ kind: String, _ urls: [URL]) -> Options {
  Options(provider: namedProvider, pactsSource: kind == "directories" ? .directories(urls) : .files(urls))
}

@Suite("ProviderVerifierOptions", .timeLimit(.minutes(1)))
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
    #expect(plan.contains(.addDirectorySource("/tmp/pacts/")))
  }

  @Test("testArgsWhenPactsSourceIsFiles")
  func fileSources() throws {
    let plan = try calls(
      Options(provider: .init(port: 8080), pactsSource: .files([URL(filePath: "/tmp/pacts/one.json"), URL(filePath: "/tmp/pacts/two.json")])))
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

  @Test
  func brokerWithoutAuthentication() throws {
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(try broker(auth: nil))))
    #expect(plan.contains(brokerCall()))
  }

  @Test
  func anEmptyPasswordIsAccepted() throws {
    let source = try broker(auth: .auth(.init(username: "ci-user", password: "")))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(brokerCall(username: "ci-user", password: "")))
  }

  @Test("testArgsWithPactBrokerBasicAuth")
  func brokerWithBasicAuth() throws {
    let source = try broker(auth: .auth(.init(username: "test-user", password: "test-pass")))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(brokerCall(username: "test-user", password: "test-pass")))
  }

  @Test("testArgsPublishingVerification")
  func publishing() throws {
    let source = try broker(providerTags: ["test", "unit"], publishResults: .init(providerVersion: "test-998877"))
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
      providerBranch: "main", providerTags: ["test"],
      publishResults: .init(providerVersion: "1.2.3", buildURL: try #require(URL(string: "https://ci/1")) as URL))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(plan.contains(.setPublishOptions(providerVersion: "1.2.3", buildURL: "https://ci/1", providerTags: ["test"], providerBranch: "main")))
    #expect(plan.contains(brokerCall(token: "test-token", providerTags: ["test"], providerBranch: "main")))
  }

  @Test
  func providerBranchWithoutPublishing() throws {
    let source = try broker(providerBranch: "feature/x", consumerVersionSelectors: [.matchingBranch()])
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(
      plan.contains(
        brokerCall(
          token: "test-token", providerBranch: "feature/x", selectors: [#"{"matchingBranch":true}"#])))
    #expect(!plan.contains { if case .setPublishOptions = $0 { true } else { false } })
  }

  @Test("testArgsBrokerWithConsumerTags")
  func brokerWithConsumerSelectors() throws {
    let source = try broker(
      consumerVersionSelectors: [
        .branch("prod", consumer: "Test-app"),
        .deployed(to: "production", consumer: "Web-app"),
      ])
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(
      plan.contains(
        brokerCall(
          token: "test-token",
          selectors: [
            #"{"branch":"prod","consumer":"Test-app"}"#,
            #"{"consumer":"Web-app","deployed":true,"environment":"production"}"#,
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
    let source = try broker(providerBranch: "main", includeWIP: PactBroker.WIPPacts(since: try localNoon(2024, 12, 30)))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(
      plan.contains(brokerCall(token: "test-token", enablePending: true, since: "2024-12-30", providerBranch: "main")))
  }

  @Test
  func wipDayUsesTheCalendarYear() throws {
    // A week-based year ("YYYY") would give 2025 for this day.
    let source = try broker(providerBranch: "main", includeWIP: PactBroker.WIPPacts(since: try localNoon(2024, 12, 30)))
    let plan = try calls(Options(provider: .init(port: 1234), pactsSource: .broker(source)))
    #expect(
      plan.contains(brokerCall(token: "test-token", enablePending: true, since: "2024-12-30", providerBranch: "main")))
    #expect(
      !plan.contains(brokerCall(token: "test-token", enablePending: true, since: "2025-12-30", providerBranch: "main")))
  }

  // MARK: - Exact plans

  @Test
  func exactFilePlan() throws {
    let options = Options(
      provider: .init(url: try #require(URL(string: "http://127.0.0.1")) as URL, port: 8080),
      pactsSource: .files([URL(filePath: "/a.json"), URL(filePath: "/b.json")]))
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
      providerBranch: "main",
      providerTags: ["test"],
      consumerVersionSelectors: [.branch("prod", consumer: "Test-app"), .mainBranch(), .matchingBranch()],
      includePending: true,
      includeWIP: PactBroker.WIPPacts(since: try localNoon(2024, 12, 30)),
      publishResults: .init(providerVersion: "1.2.3", buildURL: try #require(URL(string: "https://ci/1")) as URL))
    let options = Options(
      provider: .init(url: try #require(URL(string: "http://127.0.0.1")) as URL, port: 8080),
      pactsSource: .broker(source),
      filter: .consumers(["Web"]),
      stateChangeURL: try #require(URL(string: "https://provider.url/stateChangeURL")) as URL)
    #expect(
      try calls(options) == [
        .setProviderInfo(name: "API Provider Name", scheme: "http", host: "127.0.0.1", port: 8080, path: nil),
        .brokerSourceWithSelectors(
          url: "https://broker.url", username: nil, password: nil, token: Redacted("test-token"),
          enablePending: true, includeWIPPactsSince: "2024-12-30",
          providerTags: ["test"], providerBranch: "main",
          consumerVersionSelectors: [
            #"{"branch":"prod","consumer":"Test-app"}"#,
            #"{"mainBranch":true}"#,
            #"{"matchingBranch":true}"#,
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
    let plan = try calls(Options(provider: .init(port: 8080), pactsSource: .files([URL(filePath: "/a.json")])))
    #expect(plan.first == .setProviderInfo(name: nil, scheme: nil, host: nil, port: 8080, path: nil))
  }

  @Test
  func providerURLWithABasePath() throws {
    let url = try #require(URL(string: "http://127.0.0.1:8080/api/v1"))
    let plan = try calls(Options(provider: .init(url: url, port: 8080), pactsSource: .files([URL(filePath: "/a.json")])))
    #expect(plan.first == .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 8080, path: "/api/v1"))
  }

  @Test
  func requestTimeoutDefaultsToFiveSeconds() throws {
    let plan = try calls(Options(provider: .init(port: 8080), pactsSource: .files([URL(filePath: "/a.json")])))
    #expect(plan.contains(.setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: 5000)))
  }

  @Test(arguments: [(Duration.milliseconds(1500), UInt64(1500)), (.seconds(2), 2000), (.milliseconds(1), 1)])
  func requestTimeoutIsInMilliseconds(_ timeout: Duration, _ milliseconds: UInt64) throws {
    let options = Options(provider: .init(port: 8080), pactsSource: .files([URL(filePath: "/a.json")]), requestTimeout: timeout)
    #expect(
      try calls(options).contains(.setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: milliseconds)))
  }

  // MARK: - Validation

  @Test
  func rulePortZero() throws {
    let files = Options.PactsSource.files([URL(filePath: "/a.json")])
    #expect(rejection(Options(provider: .init(port: 0), pactsSource: files)) == "the provider port 0 is not in 1...65535")
    let url = try #require(URL(string: "http://127.0.0.1"))
    #expect(
      rejection(Options(provider: .init(url: url, port: 0), pactsSource: files))
        == "the provider port 0 is not in 1...65535")
  }

  @Test(arguments: ["http://127.0.0.1:0", "http://127.0.0.1:65536", "http://127.0.0.1:70000"])
  func ruleURLPortIsInRange(_ text: String) throws {
    let url = try #require(URL(string: text))
    let options = Options(provider: .init(url: url), pactsSource: .files([URL(filePath: "/a.json")]))
    let reason = try #require(rejection(options))
    #expect(reason == "the provider URL's port is not in 1...65535")
    expectNoURLText(reason, from: url)
  }

  @Test
  func ruleSchemeIsHTTP() throws {
    let files = Options.PactsSource.files([URL(filePath: "/a.json")])
    let ftp = try #require(URL(string: "ftp://127.0.0.1"))
    let reason = try #require(rejection(Options(provider: .init(url: ftp, port: 8080), pactsSource: files)))
    #expect(reason == "the provider URL must use http or https, but it has another scheme")
    expectNoURLText(reason, from: ftp)
    let none = try #require(URL(string: "127.0.0.1"))
    let noScheme = try #require(rejection(Options(provider: .init(url: none, port: 8080), pactsSource: files)))
    #expect(noScheme == "the provider URL must use http or https, but it has no scheme")
    expectNoURLText(noScheme, from: none)
  }

  @Test(arguments: [
    ("http://[::1]", "the provider URL has an IPv6 host, which the Pact core cannot use"),
    ("http://127.0.0.1?x=1", "the provider URL has a query, which is not supported"),
    ("http://127.0.0.1#top", "the provider URL has a fragment, which is not supported"),
    (
      "http://alice:s3cr3t@127.0.0.1",
      "the provider URL has a user name or password, which the Pact core does not send to the provider"
    ),
    (
      "http://alice@127.0.0.1",
      "the provider URL has a user name or password, which the Pact core does not send to the provider"
    ),
    ("http:///users", "the provider URL has no host"),
  ])
  func ruleProviderURLPartsAreNamedWithoutTheURL(_ text: String, _ expected: String) throws {
    let url = try #require(URL(string: text))
    let options = Options(provider: .init(url: url, port: 8080), pactsSource: .files([URL(filePath: "/a.json")]))
    let reason = try #require(rejection(options))
    #expect(reason == expected)
    expectNoURLText(reason, from: url)
  }

  @Test
  func ruleURLPortMatchesThePort() throws {
    let url = try #require(URL(string: "http://127.0.0.1:9000"))
    let options = Options(provider: .init(url: url, port: 8080), pactsSource: .files([URL(filePath: "/a.json")]))
    let reason = try #require(rejection(options))
    #expect(reason == "the provider URL's port differs from port: 8080")
    #expect(!reason.contains("9000"))
  }

  @Test
  func portFromTheURL() throws {
    let url = try #require(URL(string: "http://127.0.0.1:9000/api"))
    let options = Options(provider: .init(url: url), pactsSource: .files([URL(filePath: "/a.json")]))
    #expect(try calls(options).first == .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 9000, path: "/api"))
  }

  @Test
  func portOverrideForAURLWithoutAPort() throws {
    let url = try #require(URL(string: "https://localhost"))
    let options = Options(provider: .init(url: url, port: 8443), pactsSource: .files([URL(filePath: "/a.json")]))
    #expect(try calls(options).first == .setProviderInfo(name: nil, scheme: "https", host: "localhost", port: 8443, path: nil))
  }

  @Test
  func equalPortAndURLPortAccepted() throws {
    let url = try #require(URL(string: "http://127.0.0.1:9000"))
    let options = Options(provider: .init(url: url, port: 9000), pactsSource: .files([URL(filePath: "/a.json")]))
    #expect(rejection(options) == nil)
    #expect(try calls(options).first == .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 9000, path: nil))
  }

  @Test
  func httpURLWithoutAPortUses80() throws {
    let url = try #require(URL(string: "http://127.0.0.1"))
    let options = Options(provider: .init(url: url), pactsSource: .files([URL(filePath: "/a.json")]))
    #expect(try calls(options).first == .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 80, path: nil))
  }

  @Test
  func httpsURLWithoutAPortUses443() throws {
    let url = try #require(URL(string: "https://localhost"))
    let options = Options(provider: .init(url: url), pactsSource: .files([URL(filePath: "/a.json")]))
    #expect(try calls(options).first == .setProviderInfo(name: nil, scheme: "https", host: "localhost", port: 443, path: nil))
  }

  @Test
  func portOnlyProvider() throws {
    let options = Options(provider: .init(name: "API Provider", port: 65_535), pactsSource: directory)
    #expect(try calls(options).first == .setProviderInfo(name: "API Provider", scheme: nil, host: nil, port: 65_535, path: nil))
  }

  @Test
  func aProviderURLWithAPathIsValid() throws {
    let url = try #require(URL(string: "http://127.0.0.1/api/v1"))
    let options = Options(provider: .init(url: url, port: 8080), pactsSource: .files([URL(filePath: "/a.json")]))
    #expect(rejection(options) == nil)
    #expect(try calls(options).first == .setProviderInfo(name: nil, scheme: "http", host: "127.0.0.1", port: 8080, path: "/api/v1"))
  }

  @Test(arguments: [
    ("broker.example.com", "the broker URL must use http or https, but it has no scheme"),
    ("ftp://broker.example.com", "the broker URL must use http or https, but it has another scheme"),
    ("https:///x", "the broker URL has no host"),
    (
      "https://ci:secret@broker.example.com",
      "the broker URL has a user name or password; pass them as PactBroker(auth:) instead"
    ),
  ])
  func ruleBrokerURLIsAWebURL(_ text: String, _ expected: String) throws {
    let options = Options(provider: .init(port: 8080), pactsSource: .broker(try broker(url: text)))
    let reason = try #require(rejection(options))
    #expect(reason == expected)
    expectNoURLText(reason, from: try #require(URL(string: text)))
  }

  @Test
  func ruleStateChangeURLIsAWebURL() throws {
    func reason(_ url: URL) throws -> String {
      let options = Options(provider: namedProvider, pactsSource: directory, stateChangeURL: url)
      let text = try #require(rejection(options))
      expectNoURLText(text, from: url)
      return text
    }
    #expect(
      try reason(try #require(URL(string: "localhost:8080/state")))
        == "the state change URL must use http or https, but it has another scheme; write it with 'http://' or 'https://' in front"
    )
    // A file URL has no host either, and gets no hint.
    #expect(
      try reason(URL(filePath: "/state")) == "the state change URL must use http or https, but it has another scheme")
    #expect(
      try reason(try #require(URL(string: "http://u@127.0.0.1:9/state")))
        == "the state change URL has a user name or password, which PactSwift does not accept in a URL")
  }

  @Test
  func rulePactURLsAreWebURLs() throws {
    let valid = try #require(URL(string: "http://127.0.0.1:9/p.json"))
    func reason(_ urls: [URL]) throws -> String {
      try #require(rejection(Options(provider: .init(port: 8080), pactsSource: .urls(urls))))
    }
    let ftp = try #require(URL(string: "ftp://x/p.json"))
    let ftpReason = try reason([valid, ftp])
    #expect(ftpReason == "pact URL 2 must use http or https, but it has another scheme")
    expectNoURLText(ftpReason, from: ftp)
    let credentials = try #require(URL(string: "http://u:p@127.0.0.1:9/p.json"))
    let credentialsReason = try reason([credentials])
    #expect(
      credentialsReason
        == "pact URL 1 has a user name or password, which PactSwift does not accept in a URL; "
        + "to fetch pacts with credentials, use a .broker source with PactBroker(auth:)")
    expectNoURLText(credentialsReason, from: credentials)
  }

  @Test
  func aSchemeThatIsAUserNameIsNotPrinted() throws {
    let url = try #require(URL(string: "ci-user:tok3n@ci.example/p.json"))
    let reason = try #require(rejection(Options(provider: .init(port: 8080), pactsSource: .urls([url]))))
    #expect(reason == "pact URL 1 must use http or https, but it has another scheme; write it with 'http://' or 'https://' in front")
    #expect(!reason.contains("ci-user"))
    #expect(!reason.contains("tok3n"))
    expectNoURLText(reason, from: url)
  }

  @Test(arguments: [
    ("https://ci:tok3n@ci.example/b/1", "the build URL has a user name or password, which would be published to the broker"),
    ("ci.example/b/1", "the build URL must use http or https, but it has no scheme"),
  ])
  func ruleBuildURLIsAWebURLWithoutCredentials(_ text: String, _ expected: String) throws {
    let url = try #require(URL(string: text))
    let source = try broker(publishResults: .init(providerVersion: "1.2.3", buildURL: url))
    let reason = try #require(rejection(Options(provider: .init(port: 8080), pactsSource: .broker(source))))
    #expect(reason == expected)
    expectNoURLText(reason, from: url)
  }

  @Test
  func webURLsWithoutCredentialsAreAccepted() throws {
    let pact = try #require(URL(string: "http://127.0.0.1:9/p.json"))
    let state = try #require(URL(string: "http://127.0.0.1:9/state"))
    let urls = Options(provider: .init(port: 8080), pactsSource: .urls([pact]), stateChangeURL: state)
    #expect(rejection(urls) == nil)
    let plan = try calls(urls)
    #expect(plan.contains(.urlSource(url: "http://127.0.0.1:9/p.json", username: nil, password: nil, token: nil)))
    #expect(plan.contains(.setProviderState(url: "http://127.0.0.1:9/state", teardown: false, body: true)))

    let build = try #require(URL(string: "https://ci.example/b/1"))
    let source = try broker(publishResults: .init(providerVersion: "1.2.3", buildURL: build))
    let withBuild = Options(provider: .init(port: 8080), pactsSource: .broker(source))
    #expect(rejection(withBuild) == nil)
    #expect(
      try calls(withBuild).contains(
        .setPublishOptions(providerVersion: "1.2.3", buildURL: "https://ci.example/b/1", providerTags: [], providerBranch: nil)))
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
    #expect(rejection(options(.directories([]))) == "the directories source is empty")
    #expect(rejection(options(.urls([]))) == "the urls source is empty")
  }

  @Test(arguments: ["directories", "files"], [
    "scheme", "no scheme", "filePath", "fileURLWithPath", "host", "user", "port", "path", "query", "fragment",
    "slash", "nul",
  ])
  func ruleSourcesAreAbsoluteFileURLs(_ kind: String, _ example: String) throws {
    let url: URL
    switch example {
    case "scheme": url = try #require(URL(string: "https://example.com/p.json"))
    case "no scheme": url = try #require(URL(string: "Pacts"))
    case "filePath": url = URL(filePath: "Pacts")
    case "fileURLWithPath": url = URL(fileURLWithPath: "Pacts")
    case "host": url = try #require(URL(string: "file://server/tmp/p.json"))
    case "user": url = try #require(URL(string: "file://user:secret@localhost/tmp/p.json"))
    case "port": url = try #require(URL(string: "file://localhost:8080/tmp/p.json"))
    case "query": url = try #require(URL(string: "file:///tmp/pacts?v=2"))
    case "fragment": url = try #require(URL(string: "file:///tmp/a.json#1"))
    case "slash": url = try #require(URL(string: "file:///tmp/a%2Fb.json"))
    case "nul": url = try #require(URL(string: "file:///tmp/a%00b.json"))
    default: url = try #require(URL(string: "file:p.json"))
    }
    let reason = try #require(rejection(sourceOptions(kind, [url])))
    switch example {
    case "scheme":
      #expect(reason == "the \(kind) source must hold file URLs, but it holds a URL with another scheme")
    case "no scheme":
      #expect(reason == "the \(kind) source must hold file URLs, but it has no scheme")
    case "filePath", "fileURLWithPath":
      #expect(
        reason
          == "the \(kind) source holds a URL relative to a base URL; "
          + "pass an absolute file URL, such as base.appending(path:)")
    case "host":
      #expect(
        reason == "the \(kind) source holds a file URL with a host other than 'localhost', which is not supported")
    case "user", "port":
      #expect(reason == "the \(kind) source holds a file URL with user information or a port, which are not supported")
    case "query", "fragment":
      #expect(
        reason
          == "the \(kind) source holds a file URL with a query or fragment, which the path does not include; "
          + "build the URL with URL(filePath:) so that '?' and '#' belong to the path")
    case "slash", "nul":
      #expect(
        reason
          == "the \(kind) source holds a file URL with an encoded '/' or NUL in its path, which the core cannot "
          + "receive as the URL spells it")
    default:
      #expect(reason == "the \(kind) source must hold absolute file URLs, but the path of one of them is relative")
    }
  }

  @Test
  func theSchemeMessageDoesNotRepeatCredentials() throws {
    // The second has no scheme and still carries user information; the third carries a secret in its query.
    let examples = [
      ("https://user:secret@example.com/p.json", "but it holds a URL with another scheme"),
      ("//user:secret@example.com/p.json", "but it has no scheme"),
      ("Pacts/p.json?token=secret", "but it has no scheme"),
    ]
    // Without `//` the whole authority is the path, and the message must not print it.
    let relative = try #require(URL(string: "file:user:secret@host/p.json"))
    for kind in ["directories", "files"] {
      let reason = try #require(rejection(sourceOptions(kind, [relative])))
      #expect(reason == "the \(kind) source must hold absolute file URLs, but the path of one of them is relative")
      #expect(!reason.contains("secret"))
    }
    for (text, ending) in examples {
      let url = try #require(URL(string: text))
      for kind in ["directories", "files"] {
        let reason = try #require(rejection(sourceOptions(kind, [url])))
        #expect(reason == "the \(kind) source must hold file URLs, \(ending)")
        #expect(!reason.contains("secret"))
        #expect(!reason.contains("https"))
      }
    }
  }

  @Test
  func fileURLsThatAreAccepted() throws {
    func fileCalls(_ url: URL) throws -> [VerifierCall] {
      try calls(Options(provider: namedProvider, pactsSource: .files([url])))
    }
    let localhost = try #require(URL(string: "file://localhost/tmp/a.json"))
    #expect(try fileCalls(localhost).contains(.addFileSource("/tmp/a.json")))
    // The path is the decoded one, as the core receives it.
    #expect(
      try fileCalls(URL(filePath: "/tmp/my pacts/a%b.json")).contains(.addFileSource("/tmp/my pacts/a%b.json")))
    // `URL(filePath:)` puts `?` and `#` in the path, so a file may have them in its name.
    #expect(try fileCalls(URL(filePath: "/tmp/a#1?.json")).contains(.addFileSource("/tmp/a#1?.json")))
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
      let options = Options(provider: .init(port: 8080), pactsSource: .files([URL(filePath: "/a.json")]), requestTimeout: timeout)
      #expect(rejection(options) == "the request timeout must be at least 1 ms, got \(timeout)")
    }
  }

  @Test(arguments: [
    (Options(provider: .init(name: "", port: 8080), pactsSource: .files([URL(filePath: "/a.json")])), "the provider name is empty"),
    (
      Options(
        provider: .init(name: "", port: 8080),
        pactsSource: .broker(PactBroker(url: webBroker, auth: .token(.init("t")), providerName: "P"))),
      "the provider name is empty"
    ),
    (
      Options(
        provider: .init(port: 8080),
        pactsSource: .broker(
          PactBroker(
            withProviderTags: ["", "x"], url: webBroker, auth: .token(.init("t")), providerName: "P"))),
      "a provider tag is empty"
    ),
    (
      Options(
        provider: .init(port: 8080),
        pactsSource: .broker(
          PactBroker(url: webBroker, auth: .token(.init("t")), providerName: "P", providerBranch: ""))),
      "the provider branch is empty or blank"
    ),
    (
      Options(
        provider: .init(port: 8080),
        pactsSource: .broker(
          PactBroker(url: webBroker, auth: .token(.init("t")), providerName: "P", providerBranch: " "))),
      "the provider branch is empty or blank"
    ),
  ])
  func emptyValuesTheCoreWouldDropAreRejected(_ options: ProviderVerifier.Options, _ reason: String) {
    #expect(rejection(options) == reason)
  }

  @Test(arguments: blankSelectorRows)
  func ruleSelectorValuesAreNotBlank(_ kind: String, _ value: String, _ reason: String) throws {
    let blank: PactBroker.ConsumerVersionSelector =
      switch kind {
      case "branch": .branch(value)
      case "deployed": .deployed(to: value)
      case "released": .released(in: value)
      default: .mainBranch(consumer: value)
      }
    // The blank selector is the second, behind a valid one, so that the index is proven.
    let source = try broker(providerBranch: "main", consumerVersionSelectors: [.mainBranch(), blank])
    let options = Options(provider: .init(port: 8080), pactsSource: .broker(source))
    #expect(rejection(options) == "consumer version selector 2: \(reason)")
  }

  @Test
  func ruleMatchingBranchNeedsTheProviderBranch() throws {
    let selectors: [PactBroker.ConsumerVersionSelector] = [.mainBranch(), .matchingBranch()]
    let without = Options(
      provider: .init(port: 8080), pactsSource: .broker(try broker(consumerVersionSelectors: selectors)))
    #expect(
      rejection(without)
        == "consumer version selector 2: matchingBranch() needs the provider branch: pass PactBroker(providerBranch:)")
    let with = Options(
      provider: .init(port: 8080),
      pactsSource: .broker(try broker(providerBranch: "main", consumerVersionSelectors: selectors)))
    #expect(rejection(with) == nil)
  }

  @Test
  func ruleWIPNeedsAProviderBranchOrTags() throws {
    let wip = PactBroker.WIPPacts(since: try localNoon(2024, 12, 30))
    let reason = "including WIP pacts needs the provider branch or provider tags: pass PactBroker(providerBranch:)"
    let alone = Options(provider: .init(port: 8080), pactsSource: .broker(try broker(includeWIP: wip)))
    #expect(rejection(alone) == reason)
    let withBranch = Options(
      provider: .init(port: 8080), pactsSource: .broker(try broker(providerBranch: "main", includeWIP: wip)))
    #expect(rejection(withBranch) == nil)
    let withTags = Options(
      provider: .init(port: 8080), pactsSource: .broker(try broker(providerTags: ["main"], includeWIP: wip)))
    #expect(rejection(withTags) == nil)
  }
}
