public import Foundation

/// A matcher, as a ``PactValue`` stores it. Clients build matchers with the constructors on ``PactValue``.
struct Matcher: Sendable, Hashable {
  internal indirect enum Kind: Sendable, Hashable {
    case like(PactValue)
    case eachLike(PactValue, min: Int?, max: Int?, count: Int)
    case integerLike(Int)
    case decimalLike(DecimalExample)
    case equalTo(PactValue)
    case matchNull
    case regex(pattern: String, example: String)
    case includes(values: [String], combine: PactValue.Combine, generate: String?)
    case oneOf([PactValue])
    case eachKeyLike([String: PactValue])
    case fromProviderState(expression: String, example: PactValue)
  }

  internal let kind: Kind
}

/// The example of a ``PactValue/decimalLike(_:)-(Decimal)`` matcher. A `Double` keeps its own shortest text, so
/// small and large finite values survive.
internal enum DecimalExample: Sendable, Hashable {
  case decimal(Decimal)
  case double(Double)
}

extension PactValue {
  /// Matches by type, with `example` as the example value. 1.x: `SomethingLike`.
  ///
  /// The Pact core applies the matchers and generators inside an array to every element of that array. So an
  /// array of two or more elements that holds a matcher or generator is an invalid argument: use ``eachLike(_:min:max:count:)``
  /// for elements that look alike, or a plain array, without `like`, to match each element by position. A
  /// single-element array is allowed, and so are arrays nested deeper, such as an array inside an object.
  public static func like(_ example: PactValue) -> PactValue {
    PactValue(.matched(Matcher(kind: .like(example))))
  }

  /// Matches an array whose elements all look like `element`. 1.x: `EachLike`.
  ///
  /// With no `min` and no `max` the matcher requires at least one element. With `max` alone it also accepts an
  /// empty array, which is what Pact means by a maximum without a minimum; pass `min: 1` too to require an
  /// element. The example array holds `count` copies of the element, clamped to the bounds and to at least one.
  /// Only the first copy carries matchers and generators; the other copies are its plain example, so a generated
  /// example repeats and the pact holds each rule once. `min` below 0, `max` below 1, `min` greater than `max`
  /// (1.x swapped them), a negative `count` and an example of more than 1000 elements are invalid arguments. The
  /// bound applies to each `eachLike`, not to nested ones together.
  public static func eachLike(_ element: PactValue, min: Int? = nil, max: Int? = nil, count: Int = 1) -> PactValue {
    PactValue(.matched(Matcher(kind: .eachLike(element, min: min, max: max, count: count))))
  }

  /// Matches any integer. 1.x: `IntegerLike`. (Named `integerLike` for symmetry with `decimalLike`.)
  public static func integerLike(_ example: Int) -> PactValue {
    PactValue(.matched(Matcher(kind: .integerLike(example))))
  }

  /// Matches any decimal number. 1.x: `DecimalLike`.
  /// (Named `decimalLike` because ``PactValue/decimal(_:)`` is the plain decimal value.)
  ///
  /// The example is always written with a fractional part (`1234` becomes `1234.0`), because the Pact core's
  /// decimal rule rejects whole numbers. The Pact core reads numbers as 64-bit floats, so more than about 17
  /// significant digits are rounded in the pact. Matching is by type, so nothing fails.
  public static func decimalLike(_ example: Decimal) -> PactValue {
    PactValue(.matched(Matcher(kind: .decimalLike(.decimal(example)))))
  }

  /// Like ``decimalLike(_:)-(Decimal)``, from an integer, so `.decimalLike(1234)` is unambiguous. The Pact core
  /// reads numbers as 64-bit floats; more than about 17 significant digits are rounded in the pact.
  public static func decimalLike(_ example: Int) -> PactValue {
    .decimalLike(Decimal(example))
  }

  /// Like ``decimalLike(_:)-(Decimal)``, from a `Double` written as its own shortest text, so `1234.56` is
  /// written as `1234.56` and `1e-300` as `1e-300`. Every finite value is valid; a non-finite value fails when
  /// encoded. The Pact core reads numbers as 64-bit floats; more than about 17 significant digits are rounded in
  /// the pact.
  public static func decimalLike(_ example: Double) -> PactValue {
    PactValue(.matched(Matcher(kind: .decimalLike(.double(example)))))
  }

  /// Matches only a value equal to `example`. 1.x: `EqualTo`.
  ///
  /// An array of two or more elements that holds a matcher or generator is an invalid argument, as for
  /// ``like(_:)``.
  public static func equalTo(_ example: PactValue) -> PactValue {
    PactValue(.matched(Matcher(kind: .equalTo(example))))
  }

  /// Matches `null`. 1.x: `MatchNull`.
  /// (Named `matchNull` because `null()` would collide with ``PactValue/null``.)
  public static func matchNull() -> PactValue {
    PactValue(.matched(Matcher(kind: .matchNull)))
  }

  /// Matches strings that match the regular expression `pattern`, with `example` as the example.
  /// 1.x: `RegexLike`.
  ///
  /// The whole value must match, as if the pattern were anchored at both ends: `\d+` does not match `a1`. That is
  /// how the Pact core's matcher (Oniguruma) and Pact JVM providers read it; 1.x only checked that the example
  /// contained a match. In a header the core first trims the value, and for its multi-value headers (`Accept`,
  /// `Accept-Encoding`, `Accept-Language`, `Allow`, `Cache-Control`, `If-Match`, `If-None-Match`, `Vary` and
  /// `Access-Control-Allow-Headers`, `-Allow-Methods`, `-Expose-Headers` and `-Request-Headers`) splits it on commas
  /// and matches each trimmed element, so `.regex("[a-z]+/[a-z]+", example: "text/html, text/plain")` is valid on
  /// `Accept`; the check does the same.
  ///
  /// `Pact.run` checks the pattern and the example with the core before the mock server starts: an invalid pattern, or an example the pattern does not match, throws
  /// ``PactError/invalidInteraction(description:reason:)``.
  public static func regex(_ pattern: String, example: String) -> PactValue {
    PactValue(.matched(Matcher(kind: .regex(pattern: pattern, example: example))))
  }

  /// How the values of an ``includes(_:combine:generate:)`` matcher combine: a value must contain all of them
  /// (`and`) or any of them (`or`). Closed on purpose: another rule would be another matcher.
  public enum Combine: Sendable, Hashable { case and, or }

  /// Matches strings that contain the given substrings. 1.x: `IncludesLike`.
  ///
  /// `.and` requires every substring and is written as one `include` matcher per value, always in that array
  /// form, even for one value, so the example can differ from the substring. `.or` becomes a regular
  /// expression, `.*(a|b).*`, with each value escaped; that expression does not match across newlines. The example is `generate`, or the values joined by a space.
  /// An empty list is an invalid argument.
  ///
  /// `Pact.run` checks that the example contains every value (for `.and`, byte for byte, as the Pact core compares) or
  /// matches the expression (for `.or`); otherwise it throws ``PactError/invalidInteraction(description:reason:)``.
  public static func includes(_ values: [String], combine: Combine = .and, generate: String? = nil) -> PactValue {
    PactValue(.matched(Matcher(kind: .includes(values: values, combine: combine, generate: generate))))
  }

  /// Matches one of the values. 1.x: `OneOf`.
  ///
  /// Values with the same text are one alternative: the first is kept in order and is the example. The values must be scalars (string,
  /// number or bool). It is written as the regular expression `^(a|b)$` with each value escaped, so a value such
  /// as `100.15` becomes `100\.15`, which differs from 1.x. An empty list is an invalid argument.
  public static func oneOf(_ values: [PactValue]) -> PactValue {
    PactValue(.matched(Matcher(kind: .oneOf(values))))
  }

  /// Matches an object whose values all look like the values of `map`. 1.x: `EachKeyLike`.
  ///
  /// Takes the whole map and writes the `values` matcher at the map's own path. Every value of the object must
  /// match the type of the entries; the rules of all entries apply to every value. An entry that is not a matcher
  /// or generator matches by type, as in 1.x, so `["a": "x"]` accepts any string. An empty map is an invalid
  /// argument, and so is an entry that is an array of two or more elements holding matchers.
  public static func eachKeyLike(_ map: [String: PactValue]) -> PactValue {
    PactValue(.matched(Matcher(kind: .eachKeyLike(map))))
  }

  /// Takes the value from a provider state parameter, such as `${userId}`; `example` is used by the consumer test.
  /// 1.x: `FromProviderState` and its `ProviderStateGenerator`.
  ///
  /// An array example of two or more elements that holds a matcher or generator is an invalid argument, as for
  /// ``like(_:)``.
  public static func fromProviderState(_ expression: String, example: PactValue) -> PactValue {
    PactValue(.matched(Matcher(kind: .fromProviderState(expression: expression, example: example))))
  }
}

extension ValueEncoder {
  func encodeMatcher(_ matcher: Matcher) throws(IntegrationJSONError) -> JSONValue {
    switch matcher.kind {
    case .like(let example):
      try rejectMatcherArray(example, constructor: "like(_:)")
      let value = try encode(example)
      return .object([matcherTypeKey: .string("type"), "value": value])

    case .eachLike(let element, let minimum, let maximum, let count):
      return try encodeEachLike(element, min: minimum, max: maximum, count: count)

    case .integerLike(let example):
      return .object([matcherTypeKey: .string("integer"), "value": .int(example)])

    case .decimalLike(let example):
      let value: JSONValue
      switch example {
      case .decimal(let number): value = try JSONValue.fractional(number)
      case .double(let number): value = try JSONValue.fractional(number)
      }
      return .object([matcherTypeKey: .string("decimal"), "value": value])

    case .equalTo(let example):
      try rejectMatcherArray(example, constructor: "equalTo(_:)")
      let value = try encode(example)
      return .object([matcherTypeKey: .string("equality"), "value": value])

    case .matchNull:
      return .object([matcherTypeKey: .string("null"), "value": .null])

    case .regex(let pattern, let example):
      try checkRegexMatcher(pattern: pattern, example: example, constructor: "regex(_:example:)")
      return .object([matcherTypeKey: .string("regex"), "regex": .string(pattern), "value": .string(example)])

    case .includes(let values, let combine, let generate):
      guard !values.isEmpty else {
        throw .invalidArgument("includes(_:combine:generate:): the list of values is empty")
      }
      let exampleText = generate ?? values.joined(separator: " ")
      let example = JSONValue.string(exampleText)
      switch combine {
      case .and:
        try checkIncludesAll(values, example: exampleText)
        return .object([matcherTypeKey: includeAllMatcherType(values), "value": example])
      case .or:
        let alternatives = values.map { IntegrationJSON.escapeRegex($0) }.joined(separator: "|")
        // Checked with or without `generate`: when two values hold a newline, no alternative leaves the rest of the
        // joined example free of newlines, which `.` does not match.
        try checkRegexMatcher(
          pattern: ".*(" + alternatives + ").*", example: exampleText, constructor: "includes(_:combine:generate:)")
        return .object([matcherTypeKey: .string("regex"), "regex": .string(".*(" + alternatives + ").*"), "value": example])
      }

    case .oneOf(let values):
      return try encodeOneOf(values)

    case .eachKeyLike(let map):
      guard !map.isEmpty else { throw .invalidArgument("eachKeyLike(_:): the map is empty") }
      // The core writes `values` at the map and the rules of its entries at `*`. An entry that is not a matcher
      // matches by type, as in 1.x; without the wrapper the core would compare the values by equality.
      var entries: [String: PactValue] = [:]
      for (key, entry) in map {
        switch entry.kind {
        case .matched, .generated:
          entries[key] = entry
        default:
          try rejectMatcherArray(entry, constructor: "eachKeyLike(_:)")
          entries[key] = .like(entry)
        }
      }
      let value = try encode(.object(entries))
      return .object([matcherTypeKey: .string("values"), "value": value])

    case .fromProviderState(let expression, let example):
      try rejectMatcherArray(example, constructor: "fromProviderState(_:example:)")
      let value = try encode(example)
      return .object([
        "expression": .string(expression),
        generatorTypeKey: .string("ProviderState"),
        matcherTypeKey: .string(atPath ? "equality" : "type"),
        "value": value,
      ])
    }
  }

  /// The core puts every rule inside the array of a matcher at `[*]`, so rules meant for single elements would
  /// apply to all of them.
  private func rejectMatcherArray(_ example: PactValue, constructor: String) throws(IntegrationJSONError) {
    guard case .array(let items) = example.kind, items.count >= 2, items.contains(where: { $0.containsMatcherOrGenerator }) else {
      return
    }
    let name = String(constructor.prefix(while: { $0 != "(" }))
    if name == "eachKeyLike" {
      throw .invalidArgument(
        "\(constructor): an entry that is an array of more than one element cannot hold matchers or generators: the Pact core applies them to every element ([*]). Use eachLike for the entry"
      )
    }
    throw .invalidArgument(
      "\(constructor): an array of more than one element cannot hold matchers or generators: the Pact core applies them to every element ([*]). Use eachLike for elements that look alike, or a plain array (without \(name)) to match each element by position"
    )
  }

  /// The most elements an `eachLike` example may hold.
  static var maximumExampleCount: Int { 1000 }

  private func encodeEachLike(
    _ element: PactValue,
    min: Int?,
    max: Int?,
    count: Int
  ) throws(IntegrationJSONError) -> JSONValue {
    if let min, min < 0 { throw .invalidArgument("eachLike(_:min:max:count:): min \(min) is negative") }
    if let max, max < 1 { throw .invalidArgument("eachLike(_:min:max:count:): max \(max) is below 1") }
    if count < 0 { throw .invalidArgument("eachLike(_:min:max:count:): count \(count) is negative") }

    if let min, let max, min > max {
      throw .invalidArgument("eachLike(_:min:max:count:): min \(min) is greater than max \(max)")
    }

    let copies = Swift.max(1, Swift.min(Swift.max(count, min ?? 1), max ?? Int.max))
    if copies > Self.maximumExampleCount {
      throw .invalidArgument(
        "eachLike(_:min:max:count:): the example would hold \(copies) elements; at most \(Self.maximumExampleCount)")
    }

    // The Pact core adds the rules of every copy at the same path (`[*]`) and never removes duplicates, so only
    // the first copy carries matchers. The others are its plain example.
    let encodedElement = try encode(element)
    let plainCopy = encodedElement.plainExample
    var elements = [encodedElement]
    elements.append(contentsOf: Array(repeating: plainCopy, count: copies - 1))

    var object: [String: JSONValue] = [
      matcherTypeKey: .string("type"),
      "value": .array(elements),
    ]
    if min == nil && max == nil {
      object["min"] = .int(1)
    } else {
      if let min { object["min"] = .int(min) }
      if let max { object["max"] = .int(max) }
    }
    return .object(object)
  }

  private func encodeOneOf(_ values: [PactValue]) throws(IntegrationJSONError) -> JSONValue {
    guard !values.isEmpty else { throw .invalidArgument("oneOf(_:): the list of values is empty") }

    var unique: [PactValue] = []
    var alternatives: [String] = []
    var seen = Set<String>()
    for value in values {
      let text = try scalarText(value)
      let escaped = IntegrationJSON.escapeRegex(text)
      if seen.insert(escaped).inserted {
        unique.append(value)
        alternatives.append(escaped)
      }
    }
    let example = try encode(unique[0])
    return .object([
      matcherTypeKey: .string("regex"),
      "regex": .string("^(" + alternatives.joined(separator: "|") + ")$"),
      "value": example,
    ])
  }

  private func scalarText(_ value: PactValue) throws(IntegrationJSONError) -> String {
    switch value.kind {
    case .string(let text): return text
    case .int(let number): return String(number)
    case .double(let number):
      guard number.isFinite else { throw .nonFiniteNumber }
      return number.description
    case .decimal(let number):
      guard !number.isNaN else { throw .nonFiniteNumber }
      return number.description
    case .bool(let flag): return flag ? "true" : "false"
    default: throw .invalidArgument("oneOf(_:): the values must be strings, numbers or booleans, got \(value)")
    }
  }
}

/// The names of the headers that the Pact core splits on commas, in `pact_models/src/headers.rs` of core 0.5.14
/// (`MULTI_VALUE_HEADERS`), lowercased.
private let listHeaders: Set<String> = [
  "accept", "accept-encoding", "accept-language", "access-control-allow-headers", "access-control-allow-methods",
  "access-control-expose-headers", "access-control-request-headers", "allow", "cache-control", "if-match",
  "if-none-match", "vary",
]

extension ValueEncoder {
  /// The texts the Pact core's matcher is applied to for `example`. Elsewhere that is the example itself. In a
  /// header the core trims the value first, and for a list header (`Accept`, `Vary`, …) splits it on commas and
  /// trims each element, as `pact_models::headers::parse_header` does. `isList` is true for a list header.
  func regexTexts(of example: String) -> (texts: [String], isList: Bool) {
    guard let headerName else { return ([example], false) }
    guard listHeaders.contains(headerName.lowercased()) else {
      return ([Self.coreTrimmed(example.unicodeScalars[...])], false)
    }
    let elements = example.unicodeScalars.split(separator: ",", omittingEmptySubsequences: false)
    return (elements.map { Self.coreTrimmed($0) }, true)
  }

  /// Rust's `str::trim`: removes Unicode `White_Space` scalars from both ends. It works on scalars, as the core does.
  private static func coreTrimmed(_ scalars: Substring.UnicodeScalarView) -> String {
    var view = scalars
    while let first = view.first, first.properties.isWhitespace { view.removeFirst() }
    while let last = view.last, last.properties.isWhitespace { view.removeLast() }
    return String(view)
  }

  /// The `.and` form writes one `include` matcher per value, and the core's include matcher is Rust's
  /// `str::contains`: a substring test on UTF-8 bytes. So each text that the core matches (see `regexTexts(of:)`) must
  /// contain every value byte for byte, not by Swift's character equivalence.
  private func checkIncludesAll(_ values: [String], example: String) throws(IntegrationJSONError) {
    let (texts, isList) = regexTexts(of: example)
    for text in texts {
      guard let missing = values.first(where: { !Self.containsUTF8(text, $0) }) else { continue }
      let subject =
        isList && texts.count > 1 ? "element '\(text)' of the comma-separated header value" : "the example '\(text)'"
      throw .invalidArgument(
        "includes(_:combine:generate:): \(subject) does not contain '\(missing)', so the matcher would reject its own "
          + "example")
    }
  }

  /// Whether `text` holds `part` as a run of UTF-8 bytes, as Rust's `str::contains` decides.
  static func containsUTF8(_ text: String, _ part: String) -> Bool {
    let haystack = Array(text.utf8)
    let needle = Array(part.utf8)
    guard !needle.isEmpty else { return true }
    guard needle.count <= haystack.count else { return false }
    for start in 0...(haystack.count - needle.count)
    where haystack[start..<(start + needle.count)].elementsEqual(needle) {
      return true
    }
    return false
  }

  /// Checks a regex matcher with the core, on each text the core will match. The reason names the element of a
  /// list header. With `generated`, `example` is a value that the core generated from the pattern, and a text
  /// that does not match is reported as such, not as the caller's example.
  func checkRegexMatcher(
    pattern: String, example: String, constructor: String, generated: Bool = false
  ) throws(IntegrationJSONError) {
    let (texts, isList) = regexTexts(of: example)
    for text in texts {
      guard let problem = examples.regexMatcherCheck(pattern, text) else { continue }
      let element = isList && texts.count > 1 ? "element '\(text)' of the comma-separated header value: " : ""
      if generated, case .noMatch = problem {
        throw .invalidArgument(
          "\(constructor): " + element + "the Pact core generated '\(text)' from the pattern '\(pattern)', which the "
            + "pattern does not match as a whole; the Pact core matches the whole value")
      }
      throw .invalidArgument("\(constructor): " + element + problem.message)
    }
  }
}
