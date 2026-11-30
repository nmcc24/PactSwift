public import Foundation

/// A generator. Build one with the constructors on ``PactValue``, which return ``PactValue/generated(_:)``.
///
/// A generator stores its parameters only. The example value is produced when the pact is encoded, so a
/// generator stays deterministic and `Hashable`.
///
/// By default the Pact core verifies a generated value by type. Pass `verification: .exactExample` to pin the
/// example as 1.x did: the matcher becomes `equality`, and the generator type and its attributes are kept.
public struct Generator: Sendable, Hashable {
  internal enum Kind: Sendable, Hashable {
    case randomInt(min: Int, max: Int)
    case randomDecimal(digits: Int)
    case randomHexadecimal(digits: Int)
    case randomString(size: Int)
    case randomStringRegex(String)
    case randomUUID(UUIDFormat)
    case randomBool
    case randomDate(format: String?)
    case randomTime(format: String?)
    case randomDateTime(format: String?)
    case dateTime(format: String, example: Date)
    case dateTimeExpression(expression: String, format: String)
  }

  internal let kind: Kind
  internal let verification: GeneratorVerification
}

extension PactValue {
  private static func generator(_ kind: Generator.Kind, _ verification: GeneratorVerification) -> PactValue {
    .generated(Generator(kind: kind, verification: verification))
  }

  /// A random integer in `min...max`. 1.x: `RandomInt`.
  /// No v3 matcher enforces the range; the Pact core only checks the type. `min` above `max` is an invalid argument.
  public static func randomInt(
    min: Int = 0,
    max: Int = 2_147_483_647,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.randomInt(min: min, max: max), verification)
  }

  /// A random decimal with `digits` digits, at most 9. 1.x: `RandomDecimal`.
  /// The example is written as an integer, as in 1.x. `digits` below 1 is an invalid argument.
  public static func randomDecimal(digits: Int = 6, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomDecimal(digits: digits), verification)
  }

  /// A random hexadecimal string of `digits` characters. 1.x: `RandomHexadecimal`.
  /// `digits` below 1 is an invalid argument.
  public static func randomHexadecimal(digits: Int = 8, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomHexadecimal(digits: digits), verification)
  }

  /// A random alphanumeric string of `size` characters. 1.x: `RandomString(size:)`.
  /// `size` below 0 is an invalid argument.
  public static func randomString(size: Int = 20, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomString(size: size), verification)
  }

  /// A random string that matches the regular expression `regex`. 1.x: `RandomString(regex:)`, the `Regex` generator.
  /// The example comes from the Pact core, so encoding with a source that has no regex example throws
  /// `regexExampleUnavailable`.
  public static func randomString(regex: String, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomStringRegex(regex), verification)
  }

  /// A random UUID in the given format. 1.x: `RandomUUID`.
  public static func randomUUID(
    format: UUIDFormat = .uppercaseHyphenated,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.randomUUID(format), verification)
  }

  /// A random boolean. 1.x: `RandomBool`, written with a `boolean` matcher.
  public static func randomBool(verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomBool, verification)
  }

  /// A date. 1.x: `RandomDate`. Without a format the example is an ISO 8601 date in UTC and no `format` key is written.
  public static func randomDate(format: String? = nil, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomDate(format: format), verification)
  }

  /// A time. 1.x: `RandomTime`. Without a format the example is an ISO 8601 time in UTC and no `format` key is written.
  public static func randomTime(format: String? = nil, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomTime(format: format), verification)
  }

  /// A date and time. 1.x: `RandomDateTime`. Without a format the example is an ISO 8601 timestamp in UTC and
  /// no `format` key is written.
  public static func randomDateTime(format: String? = nil, verification: GeneratorVerification = .byType) -> PactValue {
    generator(.randomDateTime(format: format), verification)
  }

  /// A date and time written with `format`; the example is `example` formatted. 1.x: `DateTime`.
  /// The Pact core still regenerates the value as now, as in 1.x.
  public static func dateTime(
    format: String,
    example: Date,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.dateTime(format: format, example: example), verification)
  }

  /// A date and time from a date-time expression such as `today + 1 day`, written with `format`.
  /// The example is the current time formatted. 1.x: `DateTimeExpression`.
  public static func dateTimeExpression(
    _ expression: String,
    format: String,
    verification: GeneratorVerification = .byType
  ) -> PactValue {
    generator(.dateTimeExpression(expression: expression, format: format), verification)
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
  func encodeGenerator(_ generator: Generator) throws(IntegrationJSONError) -> JSONValue {
    let parts = try generatorParts(generator.kind)
    let exact = atPath || generator.verification == .exactExample

    var object = parts.attributes
    object[generatorTypeKey] = .string(parts.generatorType)
    object[matcherTypeKey] = .string(exact ? "equality" : parts.matcherType)
    if let regex = parts.regex, !exact || parts.keepsRegexWhenExact {
      object["regex"] = .string(regex)
    }
    object["value"] = parts.value
    return .object(object)
  }

  private func generatorParts(_ kind: Generator.Kind) throws(IntegrationJSONError) -> GeneratorParts {
    switch kind {
    case .randomInt(let lower, let upper):
      guard lower <= upper else {
        throw .invalidArgument("randomInt(min:max:): min \(lower) is greater than max \(upper)")
      }
      return GeneratorParts(
        generatorType: "RandomInt", matcherType: "integer",
        attributes: ["min": .int(lower), "max": .int(upper)],
        value: .int(examples.randomInt(in: lower...upper)))

    case .randomDecimal(let digits):
      guard digits >= 1 else { throw .invalidArgument("randomDecimal(digits:): digits \(digits) is below 1") }
      let capped = Swift.min(digits, 9)
      let text = examples.randomString(count: capped, from: "123456789")
      guard let number = Decimal(string: text) else {
        throw .invalidArgument("randomDecimal(digits:): the example \"\(text)\" is not a number")
      }
      return GeneratorParts(
        generatorType: "RandomDecimal", matcherType: "decimal",
        attributes: ["digits": .int(capped)],
        value: .decimal(number))

    case .randomHexadecimal(let digits):
      guard digits >= 1 else { throw .invalidArgument("randomHexadecimal(digits:): digits \(digits) is below 1") }
      return GeneratorParts(
        generatorType: "RandomHexadecimal", matcherType: "regex", regex: "^[0-9a-fA-F]+$",
        attributes: ["digits": .int(digits)],
        value: .string(examples.randomString(count: digits, from: "0123456789ABCDEF")))

    case .randomString(let size):
      guard size >= 0 else { throw .invalidArgument("randomString(size:): size \(size) is negative") }
      return GeneratorParts(
        generatorType: "RandomString", matcherType: "regex", regex: #"^[\s\S]*$"#,
        attributes: ["size": .int(size)],
        value: .string(
          examples.randomString(
            count: size, from: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")))

    case .randomStringRegex(let pattern):
      guard let example = examples.string(matchingRegex: pattern) else {
        throw .regexExampleUnavailable(pattern: pattern)
      }
      return GeneratorParts(
        generatorType: "Regex", matcherType: "regex", regex: pattern, keepsRegexWhenExact: true,
        value: .string(example))

    case .randomUUID(let format):
      let uuid = examples.uuid().uuidString
      let regex: String
      let example: String
      switch format {
      case .uppercaseHyphenated:
        regex = "^" + uuidBody.upper + "$"
        example = uuid
      case .lowercaseHyphenated:
        regex = "^" + uuidBody.lower + "$"
        example = uuid.lowercased()
      case .simple:
        regex = "^[0-9a-f]{32}$"
        example = uuid.lowercased().replacingOccurrences(of: "-", with: "")
      case .urn:
        regex = "^urn:uuid:" + uuidBody.lower + "$"
        example = "urn:uuid:" + uuid.lowercased()
      }
      return GeneratorParts(
        generatorType: "Uuid", matcherType: "regex", regex: regex,
        attributes: ["format": .string(format.rawValue)],
        value: .string(example))

    case .randomBool:
      return GeneratorParts(
        generatorType: "RandomBoolean", matcherType: "boolean",
        value: .bool(examples.randomBool()))

    case .randomDate(let format):
      return dateParts("Date", "date", format: format, iso: [.withFullDate])

    case .randomTime(let format):
      return dateParts("Time", "time", format: format, iso: [.withFullTime])

    case .randomDateTime(let format):
      return dateParts("DateTime", "timestamp", format: format, iso: [.withFullDate, .withFullTime, .withInternetDateTime])

    case .dateTime(let format, let example):
      return GeneratorParts(
        generatorType: "DateTime", matcherType: "timestamp",
        attributes: ["format": .string(format)],
        value: .string(formatted(example, format: format)))

    case .dateTimeExpression(let expression, let format):
      return GeneratorParts(
        generatorType: "DateTime", matcherType: "timestamp",
        attributes: ["expression": .string(expression), "format": .string(format)],
        value: .string(formatted(examples.now(), format: format)))
    }
  }

  private func dateParts(
    _ generatorType: String,
    _ matcherType: String,
    format: String?,
    iso: ISO8601DateFormatter.Options
  ) -> GeneratorParts {
    let now = examples.now()
    if let format {
      return GeneratorParts(
        generatorType: generatorType, matcherType: matcherType,
        attributes: ["format": .string(format)],
        value: .string(formatted(now, format: format)))
    }
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = .gmt
    formatter.formatOptions = iso
    return GeneratorParts(
      generatorType: generatorType, matcherType: matcherType,
      value: .string(formatter.string(from: now)))
  }

  /// Explicit formats use `en_US_POSIX` and the source's time zone.
  private func formatted(_ date: Date, format: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = examples.timeZone
    formatter.dateFormat = format
    return formatter.string(from: date)
  }
}
