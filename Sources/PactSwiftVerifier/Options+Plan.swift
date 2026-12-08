import Foundation
package import PactFFI

extension ProviderVerifier.Options {
  /// The calls that make the Pact core verify these options, in the order they are made, or the reason the options
  /// cannot be verified.
  ///
  /// The order is fixed: the provider's info, the sources in the order given, the filter, the provider state URL,
  /// the verification options, the publish options (when publishing) and the coloured output setting.
  package func plan() throws(ProviderVerifier.VerificationError) -> VerifierPlan {
    try validate()

    var calls: [VerifierCall] = []
    calls.append(try providerInfo())

    switch pactsSource {
    case .broker(let broker):
      calls.append(try brokerSource(broker))
    case .directories(let directories):
      // The path as the core receives it. A query or fragment is not part of the path and never reaches the core.
      calls.append(contentsOf: directories.map { .addDirectorySource($0.path(percentEncoded: false)) })
    case .files(let files):
      calls.append(contentsOf: files.map { .addFileSource($0.path(percentEncoded: false)) })
    case .urls(let urls):
      calls.append(
        contentsOf: urls.map { .urlSource(url: $0.absoluteString, username: nil, password: nil, token: nil) })
    }

    switch filter {
    case .noState?:
      calls.append(.setFilterInfo(description: nil, state: nil, noState: true))
    case .states(let states)?:
      if !states.isEmpty {
        calls.append(.setFilterInfo(description: nil, state: Self.alternation(states), noState: false))
      }
    case .descriptions(let descriptions)?:
      if !descriptions.isEmpty {
        calls.append(.setFilterInfo(description: Self.alternation(descriptions), state: nil, noState: false))
      }
    case .consumers(let consumers)?:
      if !consumers.isEmpty { calls.append(.setConsumerFilters(consumers)) }
    case nil:
      break
    }

    if let stateChangeURL {
      calls.append(.setProviderState(url: stateChangeURL.absoluteString, teardown: false, body: true))
    }

    calls.append(
      .setVerificationOptions(
        disableSSLVerification: false, requestTimeoutMilliseconds: Self.milliseconds(requestTimeout)))

    if case .broker(let broker) = pactsSource, let results = broker.verificationResults {
      // Core 0.5.14 publishes with these options' branch and tags: each pact it fetches from the broker source
      // becomes a BrokerUrl source (pact_verifier lib.rs 1442), whose publish reads the publish options (lib.rs 1738).
      // The source call's branch and tags only go into the request for the pacts. Both calls need them.
      calls.append(
        .setPublishOptions(
          providerVersion: results.providerVersion, buildURL: results.buildURL?.absoluteString,
          providerTags: broker.providerTags, providerBranch: broker.providerBranch))
    }

    calls.append(.setColouredOutput(false))
    return VerifierPlan(calls: calls)
  }

  // MARK: - Validation

  /// The broker refuses a name of only whitespace, as it does an empty one.
  private func isBlank(_ value: String) -> Bool {
    value.allSatisfy(\.isWhitespace)
  }

  private func invalid(_ reason: String) -> ProviderVerifier.VerificationError {
    .invalidOptions(.init(reason: reason))
  }

  private func validate() throws(ProviderVerifier.VerificationError) {
    if provider.port == 0 { throw invalid("the provider port 0 is not in 1...65535") }

    if let url = provider.url {
      // No message prints the URL or a part of it: it can carry credentials in its user information and its query.
      try validateWebURL(
        url, "the provider URL",
        userInformation: "the provider URL has a user name or password, which the Pact core does not send to the provider")
      // Foundation returns an IPv6 host without its brackets, and the core cannot use one.
      if url.host(percentEncoded: false)?.contains(":") == true {
        throw invalid("the provider URL has an IPv6 host, which the Pact core cannot use")
      }
      if url.query(percentEncoded: true) != nil { throw invalid("the provider URL has a query, which is not supported") }
      if url.fragment(percentEncoded: true) != nil {
        throw invalid("the provider URL has a fragment, which is not supported")
      }
      _ = try resolvedProviderPort()
    }

    if provider.name == "" { throw invalid("the provider name is empty") }

    if let stateChangeURL {
      try validateWebURL(
        stateChangeURL, "the state change URL",
        userInformation: "the state change URL has a user name or password, which PactSwift does not accept in a URL")
    }

    switch pactsSource {
    case .broker(let broker):
      try validateWebURL(
        broker.url, "the broker URL",
        userInformation: "the broker URL has a user name or password; pass them as PactBroker(auth:) instead")
      if broker.providerName.isEmpty { throw invalid("the broker's provider name is empty") }
      if let name = provider.name, name != broker.providerName {
        throw invalid("the provider name \(name) differs from the broker's provider name \(broker.providerName)")
      }
      if broker.verificationResults?.providerVersion.isEmpty == true {
        throw invalid("the provider version to publish is empty")
      }
      if let buildURL = broker.verificationResults?.buildURL {
        try validateWebURL(
          buildURL, "the build URL",
          userInformation: "the build URL has a user name or password, which would be published to the broker")
      }
      if let branch = broker.providerBranch, isBlank(branch) {
        throw invalid("the provider branch is empty or blank")
      }
      if broker.providerTags.contains("") { throw invalid("a provider tag is empty") }
      for (index, selector) in broker.consumerVersionSelectors.enumerated() {
        if let problem = selector.problem { throw invalid("consumer version selector \(index + 1): \(problem)") }
      }
      if let index = broker.consumerVersionSelectors.firstIndex(where: \.needsProviderBranch),
        broker.providerBranch == nil
      {
        throw invalid(
          "consumer version selector \(index + 1): matchingBranch() needs the provider branch: "
            + "pass PactBroker(providerBranch:)")
      }
      if broker.includeWIP != nil, broker.providerBranch == nil, broker.providerTags.isEmpty {
        throw invalid(
          "including WIP pacts needs the provider branch or provider tags: pass PactBroker(providerBranch:)")
      }
    case .directories(let directories):
      guard provider.name != nil else {
        throw invalid(
          "verifying a directory needs Provider(name:): the Pact core verifies only the pacts for that provider")
      }
      try validateFileURLs(directories, kind: "directories")
    case .files(let files):
      try validateFileURLs(files, kind: "files")
    case .urls(let urls):
      if urls.isEmpty { throw invalid("the urls source is empty") }
      for (index, url) in urls.enumerated() {
        try validateWebURL(
          url, "pact URL \(index + 1)",
          userInformation: "pact URL \(index + 1) has a user name or password, which PactSwift does not accept in a "
            + "URL; to fetch pacts with credentials, use a .broker source with PactBroker(auth:)")
      }
    }

    switch filter {
    case .states(let values)?, .descriptions(let values)?, .consumers(let values)?:
      if values.contains("") { throw invalid("a filter value is empty") }
    case .noState?, nil:
      break
    }

    guard requestTimeout >= .milliseconds(1) else {
      throw invalid("the request timeout must be at least 1 ms, got \(requestTimeout)")
    }
  }

  /// Checks the file URLs of a `.directories` or `.files` source by the same rules, in the same order and, where it
  /// can, in the same words as `Pact.checkDirectory` (Sources/PactSwift/Pact.swift), which does it for a pact's
  /// directory. Change the two together. This one checks `path(percentEncoded: false)` on purpose, because that is the
  /// string the core receives; `checkDirectory` uses `directory.path`, and for the test that the path starts with `/`
  /// the two agree. No message prints a URL or a path.
  private func validateFileURLs(_ urls: [URL], kind: String) throws(ProviderVerifier.VerificationError) {
    if urls.isEmpty { throw invalid("the \(kind) source is empty") }
    for url in urls {
      guard url.isFileURL else {
        // Neither the scheme nor any other part: a URL can carry credentials in its user information, also without a
        // scheme (`//user:secret@host/p.json`), and in its query, and its scheme can be a user name.
        throw invalid(
          url.scheme == nil
            ? "the \(kind) source must hold file URLs, but it has no scheme"
            : "the \(kind) source must hold file URLs, but it holds a URL with another scheme")
      }
      // A URL made with `URL(filePath: "Pacts")` carries the working directory as its base URL, which cannot be told
      // apart from an absolute base that the caller chose.
      guard url.baseURL == nil else {
        throw invalid(
          "the \(kind) source holds a URL relative to a base URL; "
            + "pass an absolute file URL, such as base.appending(path:)")
      }
      if let host = url.host(percentEncoded: false), !host.isEmpty, host != "localhost" {
        throw invalid("the \(kind) source holds a file URL with a host other than 'localhost', which is not supported")
      }
      // The core receives the path only, so user information, a port, a query or a fragment would be dropped without a
      // word, as they are not for the provider URL, which rejects a query and a fragment.
      if url.user(percentEncoded: true) != nil || url.password(percentEncoded: true) != nil || url.port != nil {
        throw invalid("the \(kind) source holds a file URL with user information or a port, which are not supported")
      }
      if url.query(percentEncoded: true) != nil || url.fragment(percentEncoded: true) != nil {
        throw invalid(
          "the \(kind) source holds a file URL with a query or fragment, which the path does not include; "
            + "build the URL with URL(filePath:) so that '?' and '#' belong to the path")
      }
      let path = url.path(percentEncoded: false)
      guard path.utf8.first == UInt8(ascii: "/") else {
        // Not the path: for `file:user:secret@host/p.json` it is the whole authority, with its credentials.
        throw invalid("the \(kind) source must hold absolute file URLs, but the path of one of them is relative")
      }
      // The core receives the decoded path: `%2F` would name another file than the URL spells, and `%00` cannot be
      // passed to the core at all.
      let encoded = url.path(percentEncoded: true).uppercased()
      if encoded.contains("%2F") || encoded.contains("%00") {
        throw invalid(
          "the \(kind) source holds a file URL with an encoded '/' or NUL in its path, which the core cannot "
            + "receive as the URL spells it")
      }
    }
  }

  /// Checks that `url` is an `http` or `https` URL with a host and without a user name or password. The messages name
  /// the URL by its role and print no part of it, not even its scheme: in `ci-user:tok3n@host` the scheme is
  /// `ci-user`, and a URL can carry credentials in its user information and its query. `userInformation` is the
  /// message for a URL with a user name or password, because the right advice depends on the role.
  private func validateWebURL(
    _ url: URL, _ role: String, userInformation reason: String
  ) throws(ProviderVerifier.VerificationError) {
    let scheme = url.scheme?.lowercased()
    guard scheme == "http" || scheme == "https" else {
      guard url.scheme != nil else { throw invalid("\(role) must use http or https, but it has no scheme") }
      // `localhost:8080/state` parses with the scheme `localhost` and no host.
      let hint =
        url.host(percentEncoded: true) == nil && !url.isFileURL ? "; write it with 'http://' or 'https://' in front" : ""
      throw invalid("\(role) must use http or https, but it has another scheme" + hint)
    }
    if url.user(percentEncoded: true) != nil || url.password(percentEncoded: true) != nil { throw invalid(reason) }
    guard url.host(percentEncoded: false)?.isEmpty == false else { throw invalid("\(role) has no host") }
  }

  // MARK: - Calls

  /// The port the core calls: the URL's port, else `Provider`'s port, else the scheme's default. A port that differs
  /// from the URL's is rejected; the message names the override and not the URL's port, which is part of the URL.
  private func resolvedProviderPort() throws(ProviderVerifier.VerificationError) -> UInt16 {
    guard let url = provider.url else {
      guard let port = provider.port else { throw invalid("the provider has neither a URL nor a port") }
      return port
    }
    if let urlPort = url.port {
      guard (1...65_535).contains(urlPort) else { throw invalid("the provider URL's port is not in 1...65535") }
      if let port = provider.port, Int(port) != urlPort {
        throw invalid("the provider URL's port differs from port: \(port)")
      }
      return UInt16(urlPort)
    }
    if let port = provider.port { return port }
    return url.scheme?.lowercased() == "https" ? 443 : 80
  }

  private func providerInfo() throws(ProviderVerifier.VerificationError) -> VerifierCall {
    var scheme: String?
    var host: String?
    var path: String?
    if let url = provider.url {
      scheme = url.scheme?.lowercased()
      host = url.host(percentEncoded: false)
      let urlPath = url.path(percentEncoded: true)
      path = urlPath.isEmpty || urlPath == "/" ? nil : urlPath
    }
    let name: String?
    if case .broker(let broker) = pactsSource {
      name = broker.providerName
    } else {
      name = provider.name
    }
    let port = try resolvedProviderPort()
    return .setProviderInfo(name: name, scheme: scheme, host: host, port: port, path: path)
  }

  private func brokerSource(_ broker: PactBroker) throws(ProviderVerifier.VerificationError) -> VerifierCall {
    var username: String?
    var password: Redacted?
    var token: Redacted?
    switch broker.authentication {
    case .auth(let auth)?:
      username = auth.username
      password = auth.password
    case .token(let apiToken)?:
      token = apiToken.token
    case nil:
      break
    }

    let encoder = JSONEncoder()
    // Branch names usually contain "/", and "feature\/login" in the core's log is noise.
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var selectors: [String] = []
    for (index, selector) in broker.consumerVersionSelectors.map(\.wire).enumerated() {
      do {
        let data = try encoder.encode(selector)
        selectors.append(String(decoding: data, as: UTF8.self))
      } catch {
        throw invalid("consumer version selector \(index + 1) could not be encoded: \(error)")
      }
    }

    var since: String?
    if let wip = broker.includeWIP {
      guard let day = Self.dayText(wip.sinceDate) else {
        throw invalid("the WIP pacts date could not be written as a day")
      }
      since = day
    }

    return .brokerSourceWithSelectors(
      url: broker.url.absoluteString, username: username, password: password, token: token,
      // WIP pacts need pending pacts.
      enablePending: broker.includePending || broker.includeWIP != nil,
      includeWIPPactsSince: since,
      providerTags: broker.providerTags,
      providerBranch: broker.providerBranch,
      consumerVersionSelectors: selectors, consumerVersionTags: [])
  }

  /// Each value is a regular expression with partial match; several are joined into one alternation.
  private static func alternation(_ values: [String]) -> String {
    values.count == 1 ? values[0] : values.map { "(?:\($0))" }.joined(separator: "|")
  }

  /// The calendar day of `date` in the current time zone, as `yyyy-MM-dd`. The year is the calendar year (a
  /// week-based year would give 2025 for 30 December 2024).
  private static func dayText(_ date: Date) -> String? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
    return "\(zeroPadded(year, to: 4))-\(zeroPadded(month, to: 2))-\(zeroPadded(day, to: 2))"
  }

  /// `value` in decimal with leading zeros up to `width` digits. (Not `String(format:)`: strict memory safety rejects its C varargs.)
  private static func zeroPadded(_ value: Int, to width: Int) -> String {
    let digits = String(value)
    return String(repeating: "0", count: max(0, width - digits.count)) + digits
  }

  /// Whole milliseconds, rounded down. A value that does not fit the core's unsigned long becomes its maximum.
  private static func milliseconds(_ duration: Duration) -> UInt64 {
    let (seconds, attoseconds) = duration.components
    let (scaled, scaleOverflow) = seconds.multipliedReportingOverflow(by: 1000)
    let (total, addOverflow) = scaled.addingReportingOverflow(attoseconds / 1_000_000_000_000_000)
    guard !scaleOverflow, !addOverflow, total >= 0 else { return UInt64(UInt.max) }
    return UInt64(total)
  }
}
