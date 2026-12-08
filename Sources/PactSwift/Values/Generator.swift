public import Foundation

/// A generator, as a ``PactValue`` stores it. Clients build generators with the constructors on ``PactValue``.
///
/// A generator stores its parameters only. The example value is produced when the pact is encoded, and it is fixed
/// for each kind (see `FixedExample`), so a generator stays deterministic and `Hashable`.
struct Generator: Sendable, Hashable {
  internal enum Kind: Sendable, Hashable {
    case randomInt(min: Int32, max: Int32)
    case randomDecimal(digits: Int)
    case randomHexadecimal(digits: Int)
    case randomString(size: Int)
    case randomStringRegex(pattern: String, example: String)
    case randomUUID(PactValue.UUIDFormat)
    case randomBool
    case randomDate(format: String?)
    case randomTime(format: String?)
    case randomDateTime(format: String?)
    case dateTime(format: String, example: Date)
    case dateTimeExpression(expression: String, format: String)
  }

  internal let kind: Kind
  internal let verification: PactValue.GeneratorVerification
}

extension Generator.Kind {
  /// The constructor, as the messages name it.
  var constructorName: String {
    switch self {
    case .randomInt: return "randomInt(min:max:)"
    case .randomDecimal: return "randomDecimal(digits:)"
    case .randomHexadecimal: return "randomHexadecimal(digits:)"
    case .randomString: return "randomString(size:)"
    case .randomStringRegex: return "randomString(regex:example:)"
    case .randomUUID: return "randomUUID(format:)"
    case .randomBool: return "randomBool()"
    case .randomDate: return "randomDate(format:)"
    case .randomTime: return "randomTime(format:)"
    case .randomDateTime: return "randomDateTime(format:)"
    case .dateTime: return "dateTime(format:example:)"
    case .dateTimeExpression: return "dateTimeExpression(_:format:)"
    }
  }
}

extension PactValue {
  private static func generator(_ kind: Generator.Kind, _ verification: GeneratorVerification) -> PactValue {
    PactValue(.generated(Generator(kind: kind, verification: verification)))
  }

  /// A random integer in `min...max`. 1.x: `RandomInt`.
  /// No v3 matcher enforces the range; the Pact core only checks the type. `min` above `max` is an invalid argument,
  /// and so is `min` equal to `Int32.max`, which leaves the core an empty range to generate from. The Pact core
  /// stores 32-bit bounds, so the parameters are `Int32`.
  /// The example in the pact file is `min`; the Pact core generates a value in `min...max` at run time.
  public static func randomInt(
    min: Int32 = 0,
    max: Int32 = .max,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.randomInt(min: min, max: max), verification)
  }

  /// A random decimal with `digits` digits, 1 to 9. 1.x: `RandomDecimal`.
  /// The example in the pact file has `digits` digits with the decimal point inside them: `1.23456` for the default
  /// 6 digits, `1.0` for 1 digit. The Pact core generates a random decimal at run time. `digits` outside 1...9 is
  /// an invalid argument (1.x capped it at 9).
  public static func randomDecimal(digits: Int = 6, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomDecimal(digits: digits), verification)
  }

  /// A random hexadecimal string of `digits` characters. 1.x: `RandomHexadecimal`.
  /// `digits` must be in 1...65535, the range the Pact core stores. The core picks hexadecimal digits without
  /// repeating one, so a generated value never has more than 16 characters, whatever `digits` is.
  /// The example in the pact file is the first `digits` characters of `0123456789ABCDEF`, repeated when `digits` is
  /// above 16: `01234567` for the default 8.
  public static func randomHexadecimal(digits: Int = 8, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomHexadecimal(digits: digits), verification)
  }

  /// A random alphanumeric string of `size` characters. 1.x: `RandomString(size:)`.
  /// `size` must be in 0...65535, the range the Pact core stores.
  /// The example in the pact file is the first `size` characters of `a` to `z`, `A` to `Z` and `0` to `9`, repeated
  /// when `size` is above 62: `abcdefghijklmnopqrst` for the default 20.
  public static func randomString(size: Int = 20, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomString(size: size), verification)
  }

  /// A random string that matches the regular expression `regex`. 1.x: `RandomString(regex:)`, the `Regex` generator.
  /// `example` is the example that the pact file holds, because the Pact core can only generate a random one. It
  /// must match the pattern as a whole, as for ``regex(_:example:)``. When the matcher is verified by its pattern,
  /// the core's matcher checks it, and a pattern that the generator reads and the matcher does not (such as
  /// `(?P<name>...)`) throws. Under `.exactExample` the example is checked against the pattern when Oniguruma can
  /// compile it, as written (no trimming, also in a header). A NUL character in the example throws.
  ///
  /// The pattern is also checked by generating a value with the Pact core, which must be able to do that: the core
  /// starts with Unicode off, so it generates values only for ASCII patterns without `.`, `\S`, `\W`, `\D` or negated
  /// classes:
  /// `".+"` and `"[^/]+"` fail, and `Pact.run` then throws `PactError.invalidInteraction`. Write the pattern
  /// with explicit classes, such as `"[A-Za-z0-9]+"`. A pattern that can produce a NUL character makes the core
  /// abort the whole process. `Pact.run` rejects, before the core sees them, the patterns that spell NUL out
  /// (`\x00`, `\x{0}`, `\u0000`, `[\x00-\x1F]`, `[[:cntrl:]]`, `[[:ascii:]]`) and inline flag groups that switch on
  /// Unicode (`(?u)`) or verbose mode (`(?x)`); the core itself rejects those that reach NUL through a negated
  /// class (`[^\x01-\x7F]`). The thrown reason carries the core's message.
  ///
  /// Under the default verification the value that the core generates is checked against the pattern as a whole as
  /// well. A pattern whose generated values do not all match it as a whole (for example an alternation like `v1|v10`,
  /// where the matcher stops at the first branch) can therefore throw on some runs and not on others: anchor the
  /// pattern or reorder its branches.
  public static func randomString(
    regex: String,
    example: String,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.randomStringRegex(pattern: regex, example: example), verification)
  }

  /// A random UUID in the given format. 1.x: `RandomUUID`.
  /// The example in the pact file is `00000000-0000-4000-8000-000000000000` in that format.
  public static func randomUUID(
    format: UUIDFormat = .uppercaseHyphenated,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.randomUUID(format), verification)
  }

  /// A random boolean. 1.x: `RandomBool`, written with a `boolean` matcher.
  /// The example in the pact file is `true`.
  public static func randomBool(verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomBool, verification)
  }

  /// A date. 1.x: `RandomDate`. A `format` key is always written, which differs from 1.x: `yyyy-MM-dd` without a format.
  ///
  /// The format may use date letters only, in the widths the Pact core reads and writes: `G` (1-3), `y` (2, 4, 5),
  /// `u` (4, 5), `M` (1-4), `L` and `d` (1-2) and `E` (1-4). Text in single quotes is literal. Every other letter or
  /// width is an invalid argument that names it; time letters would make the core panic when it generates the
  /// value. `Y` (week-based year) is rejected because the core writes the calendar year for it: use `y`. `e` and
  /// `c` (weekday number) are rejected because the core counts from Monday and Foundation from Sunday: use `E` or
  /// `EEEE` for the name.
  /// The example in the pact file is 2000-02-03T16:05:06.5Z formatted in UTC: `2000-02-03` for the default format.
  public static func randomDate(format: String? = nil, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomDate(format: format), verification)
  }

  /// A time. 1.x: `RandomTime`. A `format` key is always written, which differs from 1.x: `HH:mm:ssXXX` without a format.
  ///
  /// The format may use time letters and offsets only, in the widths the Pact core reads and writes: `a` (1), `h`,
  /// `H`, `m` and `s` (1-2), `S` (3), `Z` (1-3) and `X` and `x` (3, 5). Text in single quotes is literal. Every other
  /// letter or width is an invalid argument that names it.
  ///
  /// The core writes the value in the time zone of the machine that runs the test. Offsets from -12:00 to +14:00
  /// work with PactSwift's core, which carries a patch for offsets of 12 hours or more. A provider that another
  /// Rust-core verifier checks (`pact_verifier_cli`, other wrappers of the FFI library, up to at least libpact_ffi
  /// 0.5.14) still rejects such offsets until upstream fixes `pact_models`.
  ///
  /// The example in the pact file is 2000-02-03T16:05:06.5Z formatted in UTC: `16:05:06Z` for the default format.
  public static func randomTime(format: String? = nil, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomTime(format: format), verification)
  }

  /// A date and time. 1.x: `RandomDateTime`. A `format` key is always written, which differs from 1.x:
  /// `yyyy-MM-dd'T'HH:mm:ssXXX` without a format.
  ///
  /// The format may use the date letters of ``randomDate(format:verification:)`` and the time letters and offsets
  /// of ``randomTime(format:verification:)``; every other letter or width is an invalid argument that names it.
  /// The example in the pact file is 2000-02-03T16:05:06.5Z formatted in UTC: `2000-02-03T16:05:06Z` for the
  /// default format. Offsets from -12:00 to +14:00 work with PactSwift's core; see
  /// ``randomTime(format:verification:)`` for other verifiers.
  public static func randomDateTime(format: String? = nil, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomDateTime(format: format), verification)
  }

  /// A date and time written with `format`; the example is `example` formatted. 1.x: `DateTime`.
  /// The Pact core still regenerates the value as now, as in 1.x. The format follows the rules of
  /// ``randomDateTime(format:verification:)``.
  public static func dateTime(
    format: String,
    example: Date,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.dateTime(format: format, example: example), verification)
  }

  /// A date and time from a date-time expression such as `today + 1 day`, written with `format`.
  /// The example in the pact file is 2000-02-03T16:05:06.5Z formatted in UTC, not the expression applied to it: the
  /// Pact core evaluates the expression at run time, in the machine's time zone. 1.x: `DateTimeExpression`.
  ///
  /// PactSwift does not check the expression: the Pact core has no way to check one before the run. A mistyped
  /// expression, such as `tomorow`, is written into the pact file as it is; at run time the core logs that it cannot
  /// evaluate it and keeps the example, so a consumer test still passes and the value is the example, not the date
  /// the expression meant. Check new expressions once by reading the value your test receives.
  public static func dateTimeExpression(
    _ expression: String,
    format: String,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.dateTimeExpression(expression: expression, format: format), verification)
  }
}

/// The example that each generator writes into the pact file. The values are frozen for 2.x: a change writes a new
/// version of every pact that uses a generator.
internal enum FixedExample {
  static let uuid = "00000000-0000-4000-8000-000000000000"
  /// 2000-02-03T16:05:06.5Z, a Thursday. Every field differs, `h` gives `4`, `H` gives `16` and `a` gives `PM`, and
  /// `.5` is exact in binary, so `SSS` is `500`.
  static let instant = Date(timeIntervalSince1970: 949_593_906.5)
  static let decimalDigits = "123456789"
  static let hexadecimalDigits = "0123456789ABCDEF"
  static let stringAlphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

  /// The first `count` characters of `alphabet`, repeated when `count` is longer.
  static func cycled(_ alphabet: String, count: Int) -> String {
    let characters = Array(alphabet)
    guard !characters.isEmpty, count > 0 else { return "" }
    return String((0..<count).map { characters[$0 % characters.count] })
  }
}

private struct GeneratorParts {
  var generatorType: String
  var matcherType: String
  /// The matcher-only regex. It is dropped when the matcher becomes `equality`.
  var regex: String?
  /// Whether the generator itself reads `regex` (the `Regex` generator), so it stays under `equality`.
  var keepsRegexWhenExact = false
  var attributes: [String: JSONValue] = [:]
  var value: JSONValue
}

private let uuidBody = (
  lower: "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}",
  upper: "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}"
)

extension ValueEncoder {
  /// The core stores `size` and `digits` as 16-bit numbers.
  static var maximumStoredSize: Int { 65_535 }

  func encodeGenerator(_ generator: Generator) throws(IntegrationJSONError) -> JSONValue {
    let exact = atPath || generator.verification == .exactExample
    let parts = try generatorParts(generator.kind, exact: exact)

    var object = parts.attributes
    object[generatorTypeKey] = .string(parts.generatorType)
    object[matcherTypeKey] = .string(exact ? "equality" : parts.matcherType)
    if let regex = parts.regex, !exact || parts.keepsRegexWhenExact {
      object["regex"] = .string(regex)
    }
    object["value"] = parts.value
    return .object(object)
  }

  private func generatorParts(_ kind: Generator.Kind, exact: Bool) throws(IntegrationJSONError) -> GeneratorParts {
    switch kind {
    case .randomInt(let lower, let upper):
      guard lower <= upper else {
        throw .invalidArgument("randomInt(min:max:): min \(lower) is greater than max \(upper)")
      }
      guard lower < Int32.max else {
        throw .invalidArgument("randomInt(min:max:): min \(lower) leaves the Pact core an empty range")
      }
      return GeneratorParts(
        generatorType: "RandomInt", matcherType: "integer",
        attributes: ["min": .int(Int(lower)), "max": .int(Int(upper))],
        value: .int(Int(lower)))

    case .randomDecimal(let digits):
      guard digits >= 1 else { throw .invalidArgument("randomDecimal(digits:): digits \(digits) is below 1") }
      guard digits <= 9 else { throw .invalidArgument("randomDecimal(digits:): digits \(digits) is above 9") }
      // `digits` digits with the point inside them, in the shape the core's generator writes: the first `digits`
      // characters of 123456789 with the point after the first. One digit is `1.0`.
      let text = digits == 1 ? "1.0" : "1." + String(FixedExample.decimalDigits.dropFirst().prefix(digits - 1))
      return GeneratorParts(
        generatorType: "RandomDecimal", matcherType: "decimal",
        attributes: ["digits": .int(digits)],
        value: .number(text))

    case .randomHexadecimal(let digits):
      guard (1...Self.maximumStoredSize).contains(digits) else {
        throw .invalidArgument(
          "randomHexadecimal(digits:): digits \(digits) is outside 1...\(Self.maximumStoredSize), the range the Pact core stores")
      }
      return GeneratorParts(
        generatorType: "RandomHexadecimal", matcherType: "regex", regex: "^[0-9a-fA-F]+$",
        attributes: ["digits": .int(digits)],
        value: .string(FixedExample.cycled(FixedExample.hexadecimalDigits, count: digits)))

    case .randomString(let size):
      guard (0...Self.maximumStoredSize).contains(size) else {
        throw .invalidArgument(
          "randomString(size:): size \(size) is outside 0...\(Self.maximumStoredSize), the range the Pact core stores")
      }
      return GeneratorParts(
        generatorType: "RandomString", matcherType: "regex", regex: #"^[\s\S]*$"#,
        attributes: ["size": .int(size)],
        value: .string(FixedExample.cycled(FixedExample.stringAlphabet, count: size)))

    case .randomStringRegex(let pattern, let example):
      let constructor = "randomString(regex:example:)"
      // `JSONWriter` writes NUL as `\u0000`, so the check on the body text never sees it.
      guard !example.utf8.contains(0) else {
        throw .invalidArgument("\(constructor): the example contains a NUL character")
      }
      // The core's generator (Rust syntax) has to be able to read the pattern. Its value is never written.
      let generated: String
      switch examples.string(matchingRegex: pattern) {
      case .success(let text):
        generated = text
      case .failure(.noCore):
        throw .regexExampleNeedsCore(pattern: pattern)
      case .failure(.unavailable(let reason)):
        throw .regexExampleUnavailable(pattern: pattern, reason: reason)
      case .failure(.refusedBeforeTheCore(let reason)):
        throw .invalidArgument("\(constructor): " + reason)
      }
      if exact {
        // Only the generator reads the pattern under `equality`, and it writes the whole example, so the example is
        // checked as written, once: no trim and no split. Oniguruma cannot compile every pattern that the generator
        // reads, so such a pattern, and any other answer of the core, is accepted.
        switch examples.regexMatcherCheck(pattern, example) {
        case .noMatch(let reason)?, .containsNUL(let reason)?:
          throw .invalidArgument("\(constructor): " + reason)
        case .invalidPattern?, .unexpected?, nil:
          break
        }
      } else {
        // The matcher is Oniguruma's (Ruby syntax). It judges the example, and the value that the core generates at
        // run time, which the mock server's matcher then sees.
        try checkRegexMatcher(pattern: pattern, example: example, constructor: constructor)
        try checkRegexMatcher(pattern: pattern, example: generated, constructor: constructor, generated: true)
      }
      return GeneratorParts(
        generatorType: "Regex", matcherType: "regex", regex: pattern, keepsRegexWhenExact: true,
        value: .string(example))

    case .randomUUID(let format):
      let uuid = FixedExample.uuid
      let regex: String
      let example: String
      switch format {
      case .uppercaseHyphenated:
        regex = "^" + uuidBody.upper + "$"
        example = uuid
      case .lowercaseHyphenated:
        regex = "^" + uuidBody.lower + "$"
        example = uuid
      case .simple:
        regex = "^[0-9a-f]{32}$"
        example = uuid.replacingOccurrences(of: "-", with: "")
      case .urn:
        regex = "^urn:uuid:" + uuidBody.lower + "$"
        example = "urn:uuid:" + uuid
      }
      return GeneratorParts(
        generatorType: "Uuid", matcherType: "regex", regex: regex,
        attributes: ["format": .string(format.rawValue)],
        value: .string(example))

    case .randomBool:
      return GeneratorParts(
        generatorType: "RandomBoolean", matcherType: "boolean",
        value: .bool(true))

    case .randomDate(let format):
      return try dateParts("Date", "date", format: format ?? "yyyy-MM-dd", kind: .date, constructor: "randomDate(format:)")

    case .randomTime(let format):
      return try dateParts("Time", "time", format: format ?? "HH:mm:ssXXX", kind: .time, constructor: "randomTime(format:)")

    case .randomDateTime(let format):
      return try dateParts(
        "DateTime", "timestamp", format: format ?? "yyyy-MM-dd'T'HH:mm:ssXXX", kind: .timestamp,
        constructor: "randomDateTime(format:)")

    case .dateTime(let format, let example):
      try DateFormatPattern.validate(format, kind: .timestamp, constructor: "dateTime(format:example:)")
      return GeneratorParts(
        generatorType: "DateTime", matcherType: "timestamp",
        attributes: ["format": .string(format)],
        value: .string(formatted(example, format: format)))

    case .dateTimeExpression(let expression, let format):
      try DateFormatPattern.validate(format, kind: .timestamp, constructor: "dateTimeExpression(_:format:)")
      return GeneratorParts(
        generatorType: "DateTime", matcherType: "timestamp",
        attributes: ["expression": .string(expression), "format": .string(format)],
        value: .string(formatted(FixedExample.instant, format: format)))
    }
  }

  private func dateParts(
    _ generatorType: String,
    _ matcherType: String,
    format: String,
    kind: DateFormatKind,
    constructor: String
  ) throws(IntegrationJSONError) -> GeneratorParts {
    try DateFormatPattern.validate(format, kind: kind, constructor: constructor)
    return GeneratorParts(
      generatorType: generatorType, matcherType: matcherType,
      attributes: ["format": .string(format)],
      value: .string(formatted(FixedExample.instant, format: format)))
  }

  /// Formats use `en_US_POSIX` and UTC, so a pact is the same on every machine.
  private func formatted(_ date: Date, format: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone.gmt
    formatter.dateFormat = format
    return formatter.string(from: date)
  }
}
