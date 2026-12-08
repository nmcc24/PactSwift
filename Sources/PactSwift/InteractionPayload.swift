package import PactFFI

extension Interaction {
  /// The calls to make on the Pact core, with every check done. Each failure is
  /// ``PactError/invalidInteraction(_:)`` and the reason names the location.
  package func payload(examples: ExampleSource) throws(PactError) -> InteractionPayload {
    let builder = PayloadBuilder(description: description, examples: examples)
    return try builder.build(self)
  }
}

/// The core's own rule (`pact_models` `ContentType::is_json`): the media type before `;`, trimmed and lowercased,
/// has type `application` and a subtype that starts with `json`, ends in `+json`, or is `graphql`.
func isJSONContentType(_ contentType: String) -> Bool {
  let media = contentType.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
  let trimmed = (media.first ?? "").drop(while: { $0.isWhitespace })
  let text = String(trimmed.reversed().drop(while: { $0.isWhitespace }).reversed()).lowercased()
  let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
  guard parts.count == 2, parts[0] == "application" else { return false }
  let subtype = parts[1]
  return subtype.hasPrefix("json") || subtype.hasSuffix("+json") || subtype == "graphql"
}

private let reservedPrefix = "pact:"

private let httpTokenPunctuation: Set<UInt8> = Set("!#$%&'*+-.^_`|~".utf8)

/// Whether `scalar` may be in an HTTP header name, an RFC 9110 token: a letter, a digit or one of
/// ``!#$%&'*+-.^_`|~``.
private func isHTTPTokenScalar(_ scalar: Unicode.Scalar) -> Bool {
  guard scalar.isASCII else { return false }
  let byte = UInt8(truncatingIfNeeded: scalar.value)
  switch byte {
  case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"):
    return true
  default:
    return httpTokenPunctuation.contains(byte)
  }
}

/// The first character below 0x20 other than tab, or 0x7F: a header value cannot hold one.
private func firstControlCharacter(in text: String) -> Unicode.Scalar? {
  text.unicodeScalars.first { scalar in
    (scalar.value < 0x20 && scalar.value != 0x09) || scalar.value == 0x7F
  }
}

/// `U+000A`, written by hand.
private func scalarText(_ scalar: Unicode.Scalar) -> String {
  let hex = String(scalar.value, radix: 16, uppercase: true)
  return "U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
}

/// The first object key that the core would read as integration JSON, at any depth, also inside matchers.
private func reservedKey(in value: PactValue) -> String? {
  switch value.kind {
  case .object(let members):
    return reservedKey(inMembers: members)
  case .array(let items):
    for item in items {
      if let key = reservedKey(in: item) { return key }
    }
    return nil
  case .matched(let matcher):
    switch matcher.kind {
    case .like(let example), .equalTo(let example), .eachLike(let example, _, _, _):
      return reservedKey(in: example)
    case .fromProviderState(_, let example):
      return reservedKey(in: example)
    case .oneOf(let values):
      return reservedKey(in: .array(values))
    case .eachKeyLike(let map):
      return reservedKey(inMembers: map)
    case .integerLike, .decimalLike, .matchNull, .regex, .includes:
      return nil
    }
  default:
    return nil
  }
}

private func reservedKey(inMembers members: [String: PactValue]) -> String? {
  for key in sortedKeys(of: members) {
    if key.hasPrefix(reservedPrefix) { return key }
    if let member = members[key], let nested = reservedKey(in: member) { return nested }
  }
  return nil
}

private struct PayloadBuilder {
  let description: String
  let examples: ExampleSource

  func failure(_ reason: String) -> PactError {
    .invalidInteraction(.init(interactionDescription: description, reason: reason))
  }

  func noNUL(_ text: String, _ location: String) throws(PactError) {
    if text.utf8.contains(0) { throw failure("\(location) contains a NUL character") }
  }

  func encoded<T>(_ location: String, _ work: () throws(IntegrationJSONError) -> T) throws(PactError) -> T {
    do throws(IntegrationJSONError) {
      return try work()
    } catch {
      throw PactError(encodingFailure: error, description: description, location: location)
    }
  }

  func build(_ interaction: Interaction) throws(PactError) -> InteractionPayload {
    guard !description.isEmpty else { throw failure("the description is empty") }
    try noNUL(description, "description")
    guard let request = interaction.request else { throw failure("has no request") }
    guard let response = interaction.response else { throw failure("has no response") }
    guard (100...599).contains(response.status) else {
      throw failure("response status \(response.status) is outside 100...599")
    }

    var states: [ProviderStatePayload] = []
    for state in interaction.states {
      let payload = try providerState(state)
      states.append(payload)
    }
    let requestPayload = try buildRequest(request)
    let responsePayload = try buildResponse(response)
    return InteractionPayload(
      description: description,
      providerStates: states,
      request: requestPayload,
      response: responsePayload
    )
  }

  func providerState(_ state: Interaction.ProviderState) throws(PactError) -> ProviderStatePayload {
    let location = "provider state '\(state.name)'"
    guard !state.name.isEmpty else { throw failure("a provider state name is empty") }
    try noNUL(state.name, "provider state name")
    if state.params.isEmpty { return ProviderStatePayload(name: state.name, paramsJSON: nil) }
    let params = PactValue.object(state.params)
    if params.containsMatcherOrGenerator {
      throw failure("\(location): provider state parameters must be plain values")
    }
    if let key = reservedKey(in: params) {
      throw failure("\(location): object key '\(key)' is reserved by the Pact core")
    }
    let json = try encoded(location) { () throws(IntegrationJSONError) -> String in
      try IntegrationJSON.body(params, examples: examples)
    }
    try noNUL(json, location)
    return ProviderStatePayload(name: state.name, paramsJSON: json)
  }

  /// The text of one header or path value for the core, and the example of its matcher or generator.
  func parameter(
    _ value: PactValue, at kind: ParameterLocation, location: String, headerName: String? = nil
  ) throws(PactError) -> (text: String, matcherExample: String?) {
    if case .string(let plain) = value.kind { try noNUL(plain, location) }
    let encodedValue = try encoded(location) { () throws(IntegrationJSONError) -> EncodedParameter in
      try IntegrationJSON.encodedParameter(value, at: kind, examples: examples, headerName: headerName)
    }
    guard let text = encodedValue.text else { throw failure("\(location): a value is required") }
    return (text, encodedValue.matcherExample)
  }

  func hasQueryOrFragmentMark(_ path: String) -> Bool {
    path.utf8.contains(where: { $0 == UInt8(ascii: "?") || $0 == UInt8(ascii: "#") })
  }

  func queryOrFragmentInPath(_ path: String) -> String {
    "path: a plain path cannot contain '?' or '#', got '\(path)'; give query parameters as query:, and leave out the fragment, which a client never sends"
  }

  /// Whether a path holds a byte that a client percent-encodes before sending: a space, a control character or
  /// non-ASCII text. The mock server compares the path exactly as sent, so such a path can never match.
  func hasUnencodedPathByte(_ path: String) -> Bool {
    path.utf8.contains(where: { $0 <= 0x20 || $0 >= 0x7F })
  }

  func unencodedPath(_ path: String) -> String {
    let hex = Array("0123456789ABCDEF")
    var encoded = ""
    for byte in path.utf8 {
      if byte > 0x20 && byte < 0x7F {
        encoded.unicodeScalars.append(Unicode.Scalar(byte))
      } else {
        encoded.append("%")
        encoded.append(hex[Int(byte >> 4)])
        encoded.append(hex[Int(byte & 0x0F)])
      }
    }
    return "path: a plain path is matched exactly as a client sends it, percent-encoded; write '\(encoded)' instead of '\(path)'"
  }

  func buildRequest(_ request: RequestSpec) throws(PactError) -> RequestPayload {
    switch request.path.kind {
    case .string(let plain):
      guard startsWithSlash(plain) else { throw failure("path: a plain path must start with '/', got '\(plain)'") }
      if hasQueryOrFragmentMark(plain) { throw failure(queryOrFragmentInPath(plain)) }
      if hasUnencodedPathByte(plain) { throw failure(unencodedPath(plain)) }
    case .int, .double, .decimal, .bool:
      throw failure("path: a plain path must be a string that starts with '/', got \(request.path)")
    case .matched(let matcher):
      // The provider builds the path from the expression, so a slashless one is as wrong as a slashless example.
      // An expression without `${` names a provider state value, and one that starts with `${` starts with such a
      // value; neither can be judged here.
      if case .fromProviderState(let expression, _) = matcher.kind,
        expression.contains("${"), !startsWithSlash(expression), !expression.utf8.starts(with: "${".utf8)
      {
        throw failure(
          "path: a fromProviderState expression at the path that holds '${' must start with '/' or '${', got '\(expression)'"
        )
      }
      if case .fromProviderState(let expression, _) = matcher.kind,
        expression.contains("${"), hasQueryOrFragmentMark(expression)
      {
        throw failure(queryOrFragmentInPath(expression))
      }
    case .null, .array, .object, .generated:
      // `null`, arrays and objects throw while encoding; a generator is rejected below.
      break
    }
    // Before the path is encoded, so a generator nested in a matcher gets the same message, and a regex generator
    // never reaches the Pact core.
    if let generator = request.path.firstGenerator {
      throw failure(
        "path: \(generator.kind.constructorName) is a generator, and a generator cannot be at the path: the mock server "
          + "matches the path by equality on its example, and the provider is sent a newly generated path; use "
          + "regex(_:example:) for a path the client builds, or fromProviderState(_:example:) when the provider supplies it"
      )
    }
    let path = try parameter(request.path, at: .path, location: "path")
    if let example = path.matcherExample, !startsWithSlash(example) {
      throw failure("path: the example of a matcher at the path must start with '/', got '\(example)'")
    }
    if let example = path.matcherExample, hasQueryOrFragmentMark(example) {
      throw failure(queryOrFragmentInPath(example))
    }
    if let example = path.matcherExample, hasUnencodedPathByte(example) {
      throw failure(unencodedPath(example))
    }

    var query: [ParameterPayload] = []
    for name in sortedKeys(of: request.query) {
      guard let values = request.query[name] else { continue }
      let location = "query parameter '\(name)'"
      guard !name.isEmpty else { throw failure("a query parameter name is empty") }
      try noNUL(name, "query parameter name")
      guard !values.isEmpty else {
        throw failure("\(location): use [.null] for a parameter without a value")
      }
      if values.count > 1, values.contains(where: { value in
        switch value.kind {
        case .matched, .generated: true
        default: false
        }
      }) {
        throw failure("\(location): only one value of a query parameter can carry a matcher or generator")
      }
      var texts: [String?] = []
      for value in values {
        if case .string(let plain) = value.kind { try noNUL(plain, location) }
        let text = try encoded(location) { () throws(IntegrationJSONError) -> String? in
          try IntegrationJSON.parameter(value, at: .query, examples: examples)
        }
        texts.append(text)
      }
      query.append(ParameterPayload(name: name, values: texts))
    }

    let content = try buildContent(part: "request", headers: request.headers, body: request.body)
    return RequestPayload(
      method: request.method.rawValue,
      path: path.text,
      query: query,
      headers: content.headers,
      body: content.body
    )
  }

  func buildResponse(_ response: ResponseSpec) throws(PactError) -> ResponsePayload {
    let content = try buildContent(part: "response", headers: response.headers, body: response.body)
    return ResponsePayload(status: UInt16(response.status), headers: content.headers, body: content.body)
  }

  /// The headers, sorted, and the body of one part. A plain `Content-Type` value decides the body.
  func buildContent(
    part: String,
    headers: [String: PactValue],
    body: PactValue?
  ) throws(PactError) -> (headers: [ParameterPayload], body: BodyPayload?) {
    var normalized: [String: PactValue] = [:]
    var seen: Set<String> = []
    var contentType: String?
    for name in sortedKeys(of: headers) {
      guard let value = headers[name] else { continue }
      guard !name.isEmpty else { throw failure("a \(part) header name is empty") }
      try noNUL(name, "\(part) header name")
      if let found = name.unicodeScalars.first(where: { !isHTTPTokenScalar($0) }) {
        throw failure(
          "\(part) header '\(name)': a header name may hold only letters, digits and !#$%&'*+-.^_`|~ (an RFC 9110 token), found \(scalarText(found))"
        )
      }
      let lowered = name.lowercased()
      guard seen.insert(lowered).inserted else {
        throw failure("\(part) header '\(name)': the name appears twice, ignoring case")
      }
      if lowered == "content-type" {
        // The core inserts `Content-Type` case-sensitively when it sets a body, so any other case would
        // appear twice in the pact.
        normalized["Content-Type"] = value
        switch value.kind {
        case .string(let text):
          contentType = text
        case .int, .double, .decimal, .bool:
          // A plain value decides the body, and only a string can name a type.
          if body != nil {
            throw failure("\(part) header 'Content-Type': a plain Content-Type must be a string, got \(value)")
          }
        case .null, .array, .object, .matched, .generated:
          break
        }
      } else {
        normalized[name] = value
      }
    }

    var payloads: [ParameterPayload] = []
    var contentTypeMatcherExample: String?
    for name in sortedKeys(of: normalized) {
      guard let value = normalized[name] else { continue }
      let encodedValue = try parameter(
        value, at: .header, location: "\(part) header '\(name)'", headerName: name)
      if case .string(let plain) = value.kind, let control = firstControlCharacter(in: plain) {
        throw failure(
          "\(part) header '\(name)' contains the control character \(scalarText(control)); a header value cannot hold control characters other than tab"
        )
      }
      if let example = encodedValue.matcherExample, let control = firstControlCharacter(in: example) {
        throw failure(
          "\(part) header '\(name)': the example of its matcher or generator contains the control character \(scalarText(control)); a header value cannot hold control characters other than tab"
        )
      }
      if name == "Content-Type" { contentTypeMatcherExample = encodedValue.matcherExample }
      payloads.append(ParameterPayload(name: name, values: [encodedValue.text]))
    }

    var bodyPayload: BodyPayload?
    if let body {
      // A matcher or generator never decides the body (only a plain value does), so the body is JSON. Refuse one
      // whose own example says otherwise, instead of sending a body that contradicts its header.
      if contentType == nil, let example = contentTypeMatcherExample, !isJSONContentType(example) {
        throw failure(
          "\(part) header 'Content-Type': the example '\(example)' of the matcher or generator is not a JSON type, but a body is sent as JSON unless Content-Type is a plain value; give it a JSON example (for includes, pass generate:), or give Content-Type as a plain value to send a non-JSON body"
        )
      }
      let location = "\(part) body"
      if let contentType, !isJSONContentType(contentType) {
        guard case .string(let text) = body.kind else {
          throw failure(
            "\(location): a body with Content-Type \(contentType) must be a plain string; matchers apply to JSON bodies only"
          )
        }
        try noNUL(contentType, "\(part) content type")
        try noNUL(text, location)
        bodyPayload = BodyPayload(contentType: contentType, contents: text)
      } else {
        if let key = reservedKey(in: body) {
          throw failure("\(location): object key '\(key)' is reserved by the Pact core")
        }
        let json = try encoded(location) { () throws(IntegrationJSONError) -> String in
          try IntegrationJSON.body(body, examples: examples)
        }
        try noNUL(json, location)
        let type = contentType ?? "application/json"
        try noNUL(type, "\(part) content type")
        bodyPayload = BodyPayload(contentType: type, contents: json)
      }
    }

    return (payloads, bodyPayload)
  }
}

/// Whether the first byte is `/`. `hasPrefix` compares characters, so a `/` followed by a combining mark is not one.
private func startsWithSlash(_ text: String) -> Bool {
  text.utf8.first == UInt8(ascii: "/")
}
