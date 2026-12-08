public import Foundation

/// A value in a request or response of a Pact interaction: plain JSON, or JSON with matchers and generators.
///
/// Build values with literals and the static functions. Plain values describe the exact example. The matcher and
/// generator constructors, such as ``like(_:)`` and ``randomInt(min:max:verification:)``, return values that nest
/// anywhere: inside objects, arrays, `like`, `eachLike`, `eachKeyLike` and `equalTo`. The representation is
/// internal, so new matchers can be added without breaking clients; there is no `switch` over a `PactValue`.
///
/// There is no `nil` literal: write ``null``. Literals map as follows: a string literal is ``string(_:)``, an integer
/// literal ``int(_:)``, a float literal ``double(_:)``, a boolean literal ``bool(_:)``, and array and dictionary
/// literals are ``array(_:)`` and ``object(_:)``.
/// A dictionary literal with a repeated key keeps the last value.
/// Equality and hashing follow `Double` and `Decimal`: NaN is never equal to itself, and `0.0` equals `-0.0`.
public struct PactValue: Sendable, Hashable, CustomStringConvertible, ExpressibleByStringLiteral,
  ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral,
  ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral
{
  internal enum Kind: Sendable, Hashable {
    case string(String), int(Int), double(Double), decimal(Decimal), bool(Bool), null
    case array([PactValue]), object([String: PactValue])
    case matched(Matcher), generated(Generator)
  }

  internal let kind: Kind

  internal init(_ kind: Kind) {
    self.kind = kind
  }

  public static func string(_ value: String) -> PactValue { PactValue(.string(value)) }
  public static func int(_ value: Int) -> PactValue { PactValue(.int(value)) }
  public static func double(_ value: Double) -> PactValue { PactValue(.double(value)) }
  public static func decimal(_ value: Decimal) -> PactValue { PactValue(.decimal(value)) }
  public static func bool(_ value: Bool) -> PactValue { PactValue(.bool(value)) }
  public static let null = PactValue(.null)
  public static func array(_ elements: [PactValue]) -> PactValue { PactValue(.array(elements)) }
  public static func object(_ members: [String: PactValue]) -> PactValue { PactValue(.object(members)) }

  public init(stringLiteral value: String) { self.init(.string(value)) }
  public init(integerLiteral value: Int) { self.init(.int(value)) }
  public init(floatLiteral value: Double) { self.init(.double(value)) }
  public init(booleanLiteral value: Bool) { self.init(.bool(value)) }
  public init(arrayLiteral elements: PactValue...) { self.init(.array(elements)) }

  /// A repeated key keeps the last value.
  public init(dictionaryLiteral elements: (String, PactValue)...) {
    var members: [String: PactValue] = [:]
    for (key, value) in elements { members[key] = value }
    self.init(.object(members))
  }

  /// A short text for messages: `string("a")`, `int(1)`, `matcher`, `generator`. It never prints a whole tree.
  public var description: String {
    switch kind {
    case .string(let text): return "string(\"\(text)\")"
    case .int(let number): return "int(\(number))"
    case .double(let number): return "double(\(number))"
    case .decimal(let number): return "decimal(\(number))"
    case .bool(let flag): return "bool(\(flag))"
    case .null: return "null"
    case .array(let items): return "array(\(items.count) elements)"
    case .object(let members): return "object(\(members.count) members)"
    case .matched: return "matcher"
    case .generated: return "generator"
    }
  }
}

extension PactValue {
  /// Whether a matcher or generator appears here or anywhere below, through arrays and objects.
  var containsMatcherOrGenerator: Bool {
    switch kind {
    case .matched, .generated: return true
    case .array(let items): return items.contains { $0.containsMatcherOrGenerator }
    case .object(let members): return members.values.contains { $0.containsMatcherOrGenerator }
    case .string, .int, .double, .decimal, .bool, .null: return false
    }
  }
}

extension PactValue {
  /// The first generator function found here or below, through arrays, objects and every matcher that holds
  /// values (`like`, `equalTo`, `eachLike`, `oneOf`, `eachKeyLike`, and the example of `fromProviderState`).
  /// `fromProviderState` itself is not one: it is a matcher in Swift, although it writes a `ProviderState` generator.
  /// Members are visited in key order, so the answer does not depend on the dictionary's order.
  var firstGenerator: Generator? {
    switch kind {
    case .generated(let generator):
      return generator
    case .array(let items):
      return Self.firstGeneratorAmong(items)
    case .object(let members):
      return Self.firstGeneratorAmong(sortedKeys(of: members).compactMap { members[$0] })
    case .matched(let matcher):
      switch matcher.kind {
      case .like(let value), .equalTo(let value), .eachLike(let value, _, _, _):
        return value.firstGenerator
      case .oneOf(let values):
        return Self.firstGeneratorAmong(values)
      case .eachKeyLike(let members):
        return Self.firstGeneratorAmong(sortedKeys(of: members).compactMap { members[$0] })
      case .fromProviderState(_, let example):
        return example.firstGenerator
      case .integerLike, .decimalLike, .matchNull, .regex, .includes:
        return nil
      }
    case .string, .int, .double, .decimal, .bool, .null:
      return nil
    }
  }

  private static func firstGeneratorAmong(_ values: [PactValue]) -> Generator? {
    for value in values {
      if let generator = value.firstGenerator { return generator }
    }
    return nil
  }
}

extension PactValue {
  /// How the Pact core checks a generated value during provider verification.
  ///
  /// By default the Pact core verifies a generated value by type. Pass `verification: .exactExample` to pin the
  /// example as 1.x did: the matcher becomes `equality`, and the generator type and its attributes are kept.
  ///
  /// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`.
  @nonexhaustive
  public enum GeneratorVerification: Sendable, Hashable {
    /// The provider's value only has to match the type of the example (the default).
    case byType
    /// The provider's value must equal the example, as in PactSwift 1.x.
    case exactExample
  }

  /// The format of a generated UUID.
  ///
  /// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`.
  @nonexhaustive
  public enum UUIDFormat: String, Sendable, Hashable {
    case simple
    case lowercaseHyphenated = "lower-case-hyphenated"
    case uppercaseHyphenated = "upper-case-hyphenated"
    case urn = "URN"
  }
}
