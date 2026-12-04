internal import Foundation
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
    calls.append(providerInfo())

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
      // Core 0.5.13 publishes with these options' branch and tags: each pact it fetches from the broker source
      // becomes a BrokerUrl source (pact_verifier lib.rs 1419), whose publish reads the publish options (lib.rs 1708).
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
    .invalidOptions(reason: reason)
  }

  private func validate() throws(ProviderVerifier.VerificationError) {
    guard (1...65_535).contains(provider.port) else {
      throw invalid("the provider port \(provider.port) is not in 1...65535")
    }

    if let url = provider.url {
      let scheme = url.scheme?.lowercased()
      guard scheme == "http" || scheme == "https" else {
        throw invalid("the provider URL must use http or https, not \(url.scheme ?? "no scheme")")
      }
      // Foundation returns an IPv6 host without its brackets, and the core cannot use one.
      guard let host = url.host(percentEncoded: false), !host.isEmpty, !host.contains(":"),
        url.query(percentEncoded: true) == nil, url.fragment(percentEncoded: true) == nil
      else {
        throw invalid(
          "the provider URL needs a host name or IPv4 address and no query or fragment: \(url.absoluteString)")
      }
      if let urlPort = url.port, urlPort != provider.port {
        throw invalid("the provider URL's port \(urlPort) differs from the provider port \(provider.port)")
      }
    }

    if provider.name == "" { throw invalid("the provider name is empty") }

    switch pactsSource {
    case .broker(let broker):
      if broker.providerName.isEmpty { throw invalid("the broker's provider name is empty") }
      if let name = provider.name, name != broker.providerName {
        throw invalid("the provider name \(name) differs from the broker's provider name \(broker.providerName)")
      }
      if broker.verificationResults?.providerVersion.isEmpty == true {
        throw invalid("the provider version to publish is empty")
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
        // Only the scheme, and no URL text when there is none: a URL can carry credentials in its user information,
        // also without a scheme (`//user:secret@host/p.json`), and in its query.
        throw invalid(
          url.scheme.map { "the \(kind) source must hold file URLs, got the scheme '\($0)'" }
            ?? "the \(kind) source must hold file URLs, but it has no scheme")
      }
      // A URL made with `URL(filePath: "Pacts")` carries the working directory as its base URL, which cannot be told
      // apart from an absolute base that the caller chose.
      guard url.baseURL == nil else {
        throw invalid(
          "the \(kind) source holds a URL relative to a base URL; "
            + "pass an absolute file URL, such as base.appending(path:)")
      }
      if let host = url.host(percentEncoded: false), !host.isEmpty, host != "localhost" {
        throw invalid(
          "the \(kind) source holds a file URL with the host '\(host)'; "
            + "only file URLs without a host, or with 'localhost', are supported")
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

  // MARK: - Calls

  private func providerInfo() -> VerifierCall {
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
    return .setProviderInfo(name: name, scheme: scheme, host: host, port: UInt16(provider.port), path: path)
  }

  private func brokerSource(_ broker: PactBroker) throws(ProviderVerifier.VerificationError) -> VerifierCall {
    var username: String?
    var password: String?
    var token: String?
    switch broker.authentication {
    case .auth(let auth):
      username = auth.username
      password = auth.password
    case .token(let apiToken):
      token = apiToken.token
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
