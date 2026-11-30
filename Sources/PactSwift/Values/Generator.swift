/// A generator. Build one with the constructors on ``PactValue``.
public struct Generator: Sendable, Hashable {
  internal enum Kind: Sendable, Hashable {
    case placeholder
  }

  internal let kind: Kind
  internal let verification: GeneratorVerification
}

extension ValueEncoder {
  func encodeGenerator(_ generator: Generator) throws(IntegrationJSONError) -> JSONValue {
    throw .invalidArgument("generators are not available yet")
  }
}
