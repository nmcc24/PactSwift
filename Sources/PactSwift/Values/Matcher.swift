/// A matcher. Build one with the constructors on ``PactValue``.
public struct Matcher: Sendable, Hashable {
  internal enum Kind: Sendable, Hashable {
    case placeholder
  }

  internal let kind: Kind
}

extension ValueEncoder {
  func encodeMatcher(_ matcher: Matcher) throws(IntegrationJSONError) -> JSONValue {
    throw .invalidArgument("matchers are not available yet")
  }
}
