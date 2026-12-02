@testable import PactFFI
import Testing

private let fixture = """
  [
    {"type": "missing-request", "method": "GET", "path": "/users", "request": {"method": "GET", "path": "/users"}, "extra": 1},
    {"type": "request-not-found", "method": "GET", "path": "/other", "request": {"method": "GET", "path": "/other"}},
    {"type": "request-mismatch", "method": "POST", "path": "/users", "mismatches": [
      {"type": "BodyMismatch", "path": "$.name", "expected": "Mary", "actual": "Bob", "mismatch": "Expected 'Bob' to equal 'Mary'"},
      {"type": "HeaderMismatch", "key": "X-Id", "expected": "42", "actual": "{\\"a\\":[1,true,null]}", "mismatch": "different"},
      {"type": "QueryMismatch", "parameter": "q", "expected": "a", "actual": "b", "mismatch": "different"}
    ]},
    {"type": "something-new", "method": "PUT", "path": "/z"}
  ]
  """

@Test(.timeLimit(.minutes(2))) func decodesMismatchJSON() throws {
  let mismatches = try MismatchPayload.decode(json: fixture)
  #expect(mismatches.map(\.kind) == [.missingRequest, .requestNotFound, .requestMismatch, .unknown("something-new")])
  #expect(mismatches[0].method == "GET")
  #expect(mismatches[0].path == "/users")
  #expect(mismatches[0].details.isEmpty)

  let details = mismatches[2].details
  #expect(details.map(\.type) == ["BodyMismatch", "HeaderMismatch", "QueryMismatch"])
  #expect(details[0].path == "$.name")
  #expect(details[0].expected == "Mary")
  #expect(details[0].actual == "Bob")
  #expect(details[1].key == "X-Id")
  #expect(details[1].expected == "42")
  #expect(details[1].actual == #"{"a":[1,true,null]}"#)
  #expect(details[2].parameter == "q")
  #expect(details[2].mismatch == "different")
}

@Test(.timeLimit(.minutes(2))) func malformedMismatchJSONIsAnError() {
  do throws(FFIError) {
    _ = try MismatchPayload.decode(json: "{not json")
    Issue.record("invalid JSON should not decode")
  } catch {
    guard case .malformedMismatches(let json, let message) = error else {
      Issue.record("unexpected error \(error)")
      return
    }
    #expect(json == "{not json")
    #expect(!message.isEmpty)
  }
}
