import Foundation
import PactSwift
import Testing

@Suite("FromProviderState", .timeLimit(.minutes(2)))
struct FromProviderStateTests {
  private func providerState(_ example: PactValue) throws -> TestJSON {
    try parsed(.fromProviderState("${testParameter}", example: example))
  }

  @Test("testMatcher_FromProviderState_InitsWithValue")
  func initsWithValue() throws {
    #expect(try providerState("some-string")["value"]?.string == "some-string")
    #expect(try providerState(100)["value"]?.number == 100)
    #expect(try providerState(.decimal(decimal("123.45")))["value"]?.number == 123.45)
    #expect(try providerState(true)["value"]?.bool == true)
    #expect(try encoded(.fromProviderState("${id}", example: 1)) == #"{"expression":"${id}","pact:generator:type":"ProviderState","pact:matcher:type":"type","value":1}"#)
  }

  @Test("testMatcher_FromProviderState_InitsWithparameter")
  func initsWithParameter() throws {
    #expect(try providerState(100)["expression"]?.string == "${testParameter}")
  }

  @Test("testMatcher_FromProviderState_SetsRules")
  func setsRules() throws {
    #expect(try providerState("value")["pact:matcher:type"]?.string == "type")
  }

  @Test("testProviderGenerator")
  func generatorType() throws {
    #expect(try providerState("test-value")["pact:generator:type"]?.string == "ProviderState")
  }

  @Test("testProviderGenerator_WithExpression")
  func generatorKeepsTheExampleAndExpression() throws {
    let json = try providerState("test-value")
    #expect(json["value"]?.string == "test-value")
    #expect(json["expression"] != nil)
  }

  @Test("testProviderGenerator_WithType")
  func generatorKeyIsPresent() throws {
    #expect(try providerState("test-value").keys.contains("pact:generator:type"))
  }

  @Test("testProviderGenerator_SetsRules")
  func generatorSetsRules() throws {
    let json = try parsed(.fromProviderState("test-parameter", example: "test-value"))
    #expect(json["pact:generator:type"]?.string == "ProviderState")
    #expect(json["expression"]?.string == "test-parameter")
  }

  @Test func atPathTheMatcherIsEquality() throws {
    let text = try IntegrationJSON.parameter(
      .fromProviderState("/users/${id}", example: "/users/1"), at: .path, examples: fixedSource())
    #expect(text == #"{"expression":"/users/${id}","pact:generator:type":"ProviderState","pact:matcher:type":"equality","value":"/users/1"}"#)
  }
}
