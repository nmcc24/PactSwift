/// A secret that never prints. `description`, `debugDescription` and the mirror all show `<redacted>`, so `print`,
/// `dump`, `String(reflecting:)`, a value nested in another value's default description, a failed `#expect(a == b)` or
/// `XCTAssertEqual`, and a parameterised test's arguments never show it. Equality and hashing use the secret.
package struct Redacted: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  /// The secret. Only `VerifierExecutor` reads it, to hand it to the Pact core.
  package let value: String

  package init(_ value: String) {
    self.value = value
  }

  package var description: String { "<redacted>" }
  package var debugDescription: String { "<redacted>" }
  package var customMirror: Mirror { Mirror(self, children: [Mirror.Child](), displayStyle: .struct) }
}
