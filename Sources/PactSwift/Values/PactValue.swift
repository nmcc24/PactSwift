public import Foundation

/// A value in a request or response of a Pact interaction: plain JSON, or JSON with matchers and generators.
///
/// Plain cases describe the exact example. ``matched(_:)`` and ``generated(_:)`` wrap a ``Matcher`` or a
/// ``Generator``, built with the static constructors such as ``like(_:)`` and ``randomInt(min:max:verification:)``.
/// Matchers and generators nest anywhere: inside objects, arrays, `like`, `eachLike`, `eachKeyLike` and `equalTo`.
///
/// There is no `nil` literal: write `.null`. Literals map as follows: a string literal is `.string`, an integer literal `.int`, a float literal `.double`,
/// a boolean literal `.bool`, array and dictionary literals are `.array` and `.object`.
/// A dictionary literal with a repeated key keeps the last value.
/// Equality and hashing follow `Double` and `Decimal`: NaN is never equal to itself, and `0.0` equals `-0.0`.
public enum PactValue: Sendable, Hashable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral,
  ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral,
  ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral
{
  case string(String), int(Int), double(Double), decimal(Decimal), bool(Bool), null
  case array([PactValue]), object([String: PactValue])
  case matched(Matcher), generated(Generator)

  public init(stringLiteral value: String) { self = .string(value) }
  public init(integerLiteral value: Int) { self = .int(value) }
  public init(floatLiteral value: Double) { self = .double(value) }
  public init(booleanLiteral value: Bool) { self = .bool(value) }
  public init(arrayLiteral elements: PactValue...) { self = .array(elements) }

  /// A repeated key keeps the last value.
  public init(dictionaryLiteral elements: (String, PactValue)...) {
    var members: [String: PactValue] = [:]
    for (key, value) in elements { members[key] = value }
    self = .object(members)
  }
}

extension PactValue {
  /// Whether a matcher or generator appears here or anywhere below, through arrays and objects.
  var containsMatcherOrGenerator: Bool {
    switch self {
    case .matched, .generated: return true
    case .array(let items): return items.contains { $0.containsMatcherOrGenerator }
    case .object(let members): return members.values.contains { $0.containsMatcherOrGenerator }
    case .string, .int, .double, .decimal, .bool, .null: return false
    }
  }
}

/// How the Pact core checks a generated value during provider verification.
public enum GeneratorVerification: Sendable, Hashable {
  /// The provider's value only has to match the type of the example (the default).
  case byType
  /// The provider's value must equal the example, as in PactSwift 1.x.
  case exactExample
}

/// The format of a generated UUID.
public enum UUIDFormat: String, Sendable, Hashable {
  case simple
  case lowercaseHyphenated = "lower-case-hyphenated"
  case uppercaseHyphenated = "upper-case-hyphenated"
  case urn = "URN"
}
