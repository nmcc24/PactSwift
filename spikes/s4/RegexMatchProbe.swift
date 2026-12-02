internal import CPactFFI

/// SPIKE S4: parses `matching(regex, pattern, example)` and runs the core's matcher on `actuals`.
package enum RegexMatchProbe {
  package static func check(pattern: String, example: String, actuals: [String]) -> (parseError: String?, results: [String: String?]) {
    PactLogging.bootstrap()
    let expression = "matching(regex, '\(DateFormatProbe.quoted(pattern))', '\(DateFormatProbe.quoted(example))')"
    var out: [String: String?] = [:]
    var parseError: String?
    _ = try? unsafe withCString(expression, argument: "expression") { (e) throws(FFIError) -> Int in
      guard let definition = unsafe pactffi_parse_matcher_definition(e) else { parseError = "nil definition"; return 0 }
      defer { unsafe pactffi_matcher_definition_delete(definition) }
      if let message = unsafe pactffi_matcher_definition_error(definition) {
        parseError = unsafe takeOwnedCString(UnsafeMutablePointer(mutating: message)); return 0
      }
      guard let iterator = unsafe pactffi_matcher_definition_iter(definition) else { parseError = "no iter"; return 0 }
      defer { unsafe pactffi_matching_rule_iter_delete(iterator) }
      guard let item = unsafe pactffi_matching_rule_iter_next(iterator), let rule = unsafe pactffi_matching_rule_pointer(item)
      else { parseError = "no rule"; return 0 }
      for actual in actuals {
        let r: String? = example.withCString { ex in actual.withCString { ac in
          unsafe takeOwnedCString(UnsafeMutablePointer(mutating: pactffi_matches_string_value(rule, ex, ac, 0)))
        } }
        out[actual] = .some(r)
      }
      return 0
    }
    return (parseError, out)
  }
}
