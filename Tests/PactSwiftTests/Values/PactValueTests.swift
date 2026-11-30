import Foundation
import PactSwift
import Testing

@Suite("PactValue")
struct PactValueTests {
  @Test func stringLiteral() {
    let value: PactValue = "text"
    #expect(value == .string("text"))
  }

  @Test func integerLiteral() {
    let value: PactValue = 42
    #expect(value == .int(42))
  }

  @Test func floatLiteralBecomesDouble() {
    let value: PactValue = 1.5
    #expect(value == .double(1.5))
  }

  @Test func booleanLiteral() {
    let value: PactValue = true
    #expect(value == .bool(true))
  }

  @Test func nilLiteralIsNull() {
    let value: PactValue = nil
    #expect(value == .null)
  }

  @Test func arrayLiteral() {
    let value: PactValue = [1, "two", nil]
    #expect(value == .array([.int(1), .string("two"), .null]))
  }

  @Test func dictionaryLiteral() {
    let value: PactValue = ["a": 1, "b": "two"]
    #expect(value == .object(["a": .int(1), "b": .string("two")]))
  }

  @Test func nestedObjectAndArray() {
    let value: PactValue = ["list": [1, [2, 3]], "object": ["inner": true]]
    let expected = PactValue.object([
      "list": .array([.int(1), .array([.int(2), .int(3)])]),
      "object": .object(["inner": .bool(true)]),
    ])
    #expect(value == expected)
  }

  @Test func repeatedDictionaryKeyKeepsTheLastValue() {
    let value = PactValue(dictionaryLiteral: ("key", 1), ("key", 2))
    #expect(value == .object(["key": .int(2)]))
  }

  @Test func isSendable() {
    func requireSendable<T: Sendable>(_ value: T) -> T { value }
    #expect(requireSendable(PactValue.string("x")) == .string("x"))
  }

  @Test func isHashable() {
    let values: Set<PactValue> = [.string("a"), .string("a"), .int(1), .array([.null]), .array([.null])]
    #expect(values.count == 3)
  }

  @Test func differentCasesAreNotEqual() {
    #expect(PactValue.int(1) != PactValue.double(1))
    #expect(PactValue.string("1") != PactValue.int(1))
  }
}
