import Foundation
import PactSwift
import Testing

@Suite("EachLike", .timeLimit(.minutes(2)))
struct EachLikeTests {
  @Test("testMatcher_EachLike_InitsWithValue")
  func initsWithValue() throws {
    #expect(try encoded(.eachLike("foo")) == #"{"min":1,"pact:matcher:type":"type","value":["foo"]}"#)
    #expect(try encoded(.eachLike(12345)) == #"{"min":1,"pact:matcher:type":"type","value":[12345]}"#)
    #expect(try encoded(.eachLike(["foo": 123.45])) == #"{"min":1,"pact:matcher:type":"type","value":[{"foo":123.45}]}"#)
  }

  @Test("testMatcher_EachLike_InitsWithDefault_MinValue")
  func initsWithDefaultMin() throws {
    #expect(try parsed(.eachLike("foo"))["min"]?.number == 1)
  }

  @Test("testMatcher_EachLike_InitsWithProvided_MinValue")
  func initsWithProvidedMin() throws {
    let json = try parsed(.eachLike("foo", min: 99))
    #expect(json["min"]?.number == 99)
    #expect(json["value"]?.items?.count == 99)
  }

  @Test("testMatcher_EachLike_InitsWithout_MaxValue")
  func initsWithoutMax() throws {
    #expect(try parsed(.eachLike("foo"))["max"] == nil)
  }

  @Test("testMatcher_EachLike_InitsWithProvided_MaxValue")
  func initsWithProvidedMax() throws {
    #expect(try encoded(.eachLike("foo", max: 5)) == #"{"max":5,"pact:matcher:type":"type","value":["foo"]}"#)
  }

  @Test("testMatcher_EachLike_InitsWithMinAndMaxValue")
  func initsWithMinAndMax() throws {
    #expect(try encoded(.eachLike("foo", min: 1, max: 5)) == #"{"max":5,"min":1,"pact:matcher:type":"type","value":["foo"]}"#)
  }

  @Test("testMatcher_EachLike_InitsWithCount")
  func initsWithCount() throws {
    #expect(try encoded(.eachLike("foo", count: 3)) == #"{"min":1,"pact:matcher:type":"type","value":["foo","foo","foo"]}"#)
  }

  @Test("testMatcher_EachLike_SetsMinMaxRules")
  func setsMinMaxRules() throws {
    let json = try parsed(.eachLike("test", min: 0, max: 666, count: 123))
    #expect(json["pact:matcher:type"]?.string == "type")
    #expect(json["min"]?.number == 0)
    #expect(json["max"]?.number == 666)
    #expect(json["value"]?.items?.count == 123)
  }

  @Test("testMatcher_EachLike_SetsDefaultMinParametersRules")
  func setsDefaultMinParametersRules() throws {
    let json = try parsed(.eachLike("test"))
    #expect(json["min"]?.number == 1)
    #expect(json["max"] == nil)
  }

  @Test("testMatcher_EachLike_OmitsMaxParametersRules")
  func omitsMaxParametersRules() throws {
    let json = try parsed(.eachLike("test", min: 5))
    #expect(json["min"]?.number == 5)
    #expect(json["max"] == nil)
  }

  @Test("testMatcher_EachLike_OmitsDefaultMinParametersRules")
  func omitsDefaultMinParametersRules() throws {
    let json = try parsed(.eachLike("test", max: 10))
    #expect(json["max"]?.number == 10)
    #expect(json["min"] == nil)
  }

  @Test("testMatcher_EachLike_HandlesBogusMinMax")
  func handlesBogusMinMax() throws {
    #expect(throws: IntegrationJSONError.invalidArgument("eachLike(_:min:max:count:): min 5 is greater than max 3")) {
      try encoded(.eachLike("test", min: 5, max: 3))
    }
  }

  @Test func equalBoundsAreAccepted() throws {
    let json = try parsed(.eachLike("a", min: 3, max: 3))
    #expect(json["min"]?.number == 3)
    #expect(json["max"]?.number == 3)
    #expect(json["value"]?.items?.count == 3)
  }

  @Test func countIsClampedIntoTheBounds() throws {
    #expect(try parsed(.eachLike("a", max: 2, count: 9))["value"]?.items?.count == 2)
    #expect(try parsed(.eachLike("a", count: 0))["value"]?.items?.count == 1)
  }

  @Test func copiesAfterTheFirstArePlain() throws {
    #expect(
      try encoded(.eachLike(["id": .integerLike(1)], count: 3))
        == #"{"min":1,"pact:matcher:type":"type","value":[{"id":{"pact:matcher:type":"integer","value":1}},{"id":1},{"id":1}]}"#)
  }

  @Test func theBoundAppliesToTheClampedCopies() throws {
    #expect(try parsed(.eachLike("a", max: 5, count: 2000))["value"]?.items?.count == 5)
    #expect(try parsed(.eachLike("a", min: 10, max: 2000))["value"]?.items?.count == 10)
    #expect(try parsed(.eachLike("a", count: 1000))["value"]?.items?.count == 1000)
  }
}
