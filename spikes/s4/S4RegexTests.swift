import Foundation
@testable import PactFFI
import Testing

@Suite(.serialized) struct S4Regex {
  @Test(arguments: [
    (#"\d+"#, "123", ["123", "abc123def", "123abc", "abc"]),
    (#"^\d+$"#, "123", ["123", "abc123def"]),
    (#"[a-z]+"#, "abc", ["abc", "ABCxyzDEF", "ABC"]),
    (#"/users/\d+"#, "/users/1", ["/users/42", "/api/users/42/extra", "/users/x"]),
    ("foo|bar", "foo", ["foo", "xbarx", "foobar"]),
  ])
  func probe(_ c: (String, String, [String])) {
    let (err, results) = RegexMatchProbe.check(pattern: c.0, example: c.1, actuals: c.2)
    print("S4 probe pattern=\(c.0) parseError=\(err ?? "nil")")
    for a in c.2 { print("S4   actual=\(a) -> \(results[a].map { $0 ?? "MATCH" } ?? "not run")") }
  }

  @Test(arguments: [#"[^\x01-\xFF]"#, #"[^[:^cntrl:]]"#])
  func generatorPatternWithCheckIsFlagged(_ p: String) {
    print("S4 mayProduceNUL(\(p)) = \(RegexExample.mayProduceNUL(p))")
  }

  #if os(macOS)
  @Test func exitGenerateNegatedRange() async {
    let r = await #expect(processExitsWith: .success, observing: [\.standardOutputContent, \.standardErrorContent]) {
      PactLogging.bootstrap(); let v = RegexExample.generate(matching: #"[^\x01-\xFF]"#)
      print("S4CHILD generate([^\\x01-\\xFF]) = \(v.map { Array($0.utf8) }.map { "\($0)" } ?? "nil")")
    }
    print("S4 exit [^\\x01-\\xFF]: \(String(describing: r?.exitStatus)) stdout=\(r.map { String(decoding: $0.standardOutputContent, as: UTF8.self) } ?? "") stderr=\(r.map { String(decoding: $0.standardErrorContent, as: UTF8.self).suffix(600) } ?? "")")
  }
  @Test func exitGenerateNotNotCntrl() async {
    let r = await #expect(processExitsWith: .success, observing: [\.standardOutputContent, \.standardErrorContent]) {
      PactLogging.bootstrap(); let v = RegexExample.generate(matching: #"[^[:^cntrl:]]"#)
      print("S4CHILD generate([^[:^cntrl:]]) = \(v.map { Array($0.utf8) }.map { "\($0)" } ?? "nil")")
    }
    print("S4 exit [^[:^cntrl:]]: \(String(describing: r?.exitStatus)) stdout=\(r.map { String(decoding: $0.standardOutputContent, as: UTF8.self) } ?? "") stderr=\(r.map { String(decoding: $0.standardErrorContent, as: UTF8.self).suffix(600) } ?? "")")
  }
  #endif
}

#if os(macOS)
@Suite struct S4RegexExtra {
  @Test(arguments: [#"\p{Cc}"#, #"[[:^graph:]]"#, #"(?s-u:.)"#, #"[^\x01-\x7F]"#, #"[[:^print:]&&[\t-\r]]"#, #"[[:^print:]&&[^[:^ascii:]]]"#, #"[\t-\r[:^print:]--[\x01-\x7F]]"#])
  func extra(_ p: String) async {
    print("S4 extra mayProduceNUL(\(p)) = \(RegexExample.mayProduceNUL(p))")
    let r = await #expect(processExitsWith: .success, observing: [\.standardOutputContent, \.standardErrorContent]) { [p = p as String] in
      PactLogging.bootstrap()
      let v = RegexExample.generateWithoutNULCheck(matching: p)
      print("S4CHILD = \(v.map { "\(Array($0.utf8))" } ?? "nil")")
    }
    print("S4 extra \(p): exit=\(String(describing: r?.exitStatus)) out=\(r.map { String(decoding: $0.standardOutputContent, as: UTF8.self) } ?? "-") err=\(r.map { String(decoding: $0.standardErrorContent, as: UTF8.self) } ?? "-")")
  }
}
#endif
