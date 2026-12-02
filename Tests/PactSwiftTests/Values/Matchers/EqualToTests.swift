import Foundation
import PactSwift
import Testing

@Suite("EqualTo", .timeLimit(.minutes(2)))
struct EqualToTests {
  @Test("testMatcher_Equal_InitsWithToString")
  func initsWithString() throws {
    #expect(try encoded(.equalTo("TestValue")) == #"{"pact:matcher:type":"equality","value":"TestValue"}"#)
  }

  @Test("testMatcher_Equal_InitsWithToInt")
  func initsWithInt() throws {
    #expect(try encoded(.equalTo(32)) == #"{"pact:matcher:type":"equality","value":32}"#)
  }

  @Test("testMatcher_EqualTo_InitsWithDouble")
  func initsWithDouble() throws {
    #expect(try encoded(.equalTo(128.32)) == #"{"pact:matcher:type":"equality","value":128.32}"#)
  }

  @Test("testMatcher_EqualTo_InitsWithArrayOfStrings")
  func initsWithArrayOfStrings() throws {
    #expect(try encoded(.equalTo(["TestValue", "Teapot"])) == #"{"pact:matcher:type":"equality","value":["TestValue","Teapot"]}"#)
  }

  @Test("testMatcher_EqualTo_InitsWithDecimal")
  func initsWithDecimal() throws {
    #expect(try encoded(.equalTo(.decimal(decimal("123.45")))) == #"{"pact:matcher:type":"equality","value":123.45}"#)
  }

  @Test("testMatcher_EqualTo_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.equalTo("test"))["pact:matcher:type"]?.string == "equality")
  }
}
