package import PactFFI

extension PactError {
  /// One request problem that the mock server found while the test ran.
  public struct Mismatch: Sendable, Hashable, CustomStringConvertible {
    /// What kind of problem the mock server found.
    ///
    /// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`.
    /// `unknown` holds a kind that this version of PactSwift does not name. `Pact.run` treats every kind except
    /// `missingRequest`, a new case included, as a request the mock server received but could not match: when the test
    /// body throws after such a request, `run` throws ``PactError/verificationFailed(_:)``.
    @nonexhaustive
    public enum Kind: Sendable, Hashable {
      /// An expected request never arrived.
      case missingRequest
      /// A request arrived that no interaction expects.
      case requestNotFound
      /// A request matched an interaction by method and path, but not in every part.
      case requestMismatch
      case unknown(String)

      var text: String {
        switch self {
        case .missingRequest: "missing-request"
        case .requestNotFound: "request-not-found"
        case .requestMismatch: "request-mismatch"
        case .unknown(let text): text
        }
      }
    }

    public struct Detail: Sendable, Hashable, CustomStringConvertible {
      /// BodyMismatch, HeaderMismatch, QueryMismatch, ...
      public let type: String
      public let path: String?
      public let key: String?
      public let parameter: String?
      /// JSON text for a `BodyMismatch` (`"\"Mary\""`), plain text otherwise.
      public let expected: String?
      public let actual: String?
      /// The core's "mismatch" text.
      public let message: String?

      package init(_ detail: MismatchPayload.Detail) {
        type = detail.type
        path = detail.path
        key = detail.key
        parameter = detail.parameter
        expected = detail.expected
        actual = detail.actual
        message = detail.mismatch
      }

      public var description: String {
        var text = type
        if let path { text += " at \(path)" }
        if let key { text += " for '\(key)'" }
        if let parameter { text += " for '\(parameter)'" }
        if expected != nil || actual != nil {
          text += ": expected \(expected ?? "nothing"), got \(actual ?? "nothing")"
        }
        if let message { text += " (\(message))" }
        return text
      }
    }

    public let kind: Kind
    public let method: String?
    public let path: String?
    public let details: [Detail]

    package init(_ payload: MismatchPayload) {
      switch payload.kind {
      case .missingRequest: kind = .missingRequest
      case .requestNotFound: kind = .requestNotFound
      case .requestMismatch: kind = .requestMismatch
      case .unknown(let text): kind = .unknown(text)
      }
      method = payload.method
      path = payload.path
      details = payload.details.map { Detail($0) }
    }

    /// One line per mismatch, then one indented line per detail, for example
    /// `request-mismatch POST /users:` and below it `  BodyMismatch at $.name: expected "Mary", got "Bob" (<message>)`.
    public var description: String {
      var line = kind.text
      if let method { line += " \(method)" }
      if let path { line += " \(path)" }
      if details.isEmpty { return line }
      var lines = [line + ":"]
      for detail in details { lines.append("  " + detail.description) }
      return lines.joined(separator: "\n")
    }
  }
}
