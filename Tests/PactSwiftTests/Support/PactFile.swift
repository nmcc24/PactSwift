import Foundation
import PactSwift
import Testing

extension TestJSON {
  /// The interaction with this description in a pact file, or nil.
  func interaction(_ description: String) -> TestJSON? {
    self["interactions"]?.items?.first { $0["description"]?.string == description }
  }

  /// On an interaction: the JSON paths of `<part>.matchingRules.body`, where part is "request" or "response".
  func bodyRulePaths(_ part: String) -> Set<String> {
    self[part]?["matchingRules"]?["body"]?.keys ?? []
  }

  /// On an interaction: `<part>.generators.body[path]`, or nil.
  func bodyGenerator(_ part: String, at path: String) -> TestJSON? {
    self[part]?["generators"]?["body"]?[path]
  }
}

extension HTTPReply {
  /// The reply body parsed as JSON.
  func json() throws -> TestJSON {
    try TestJSON.parse(text)
  }
}

/// The pact file `<consumer>-<provider>.json` in `directory`, parsed.
func readPact(in directory: URL, consumer: String, provider: String) throws -> TestJSON {
  try readPact(at: directory.appending(path: "\(consumer)-\(provider).json"))
}

/// Whether `<consumer>-<provider>.json` exists in `directory`.
func pactFileExists(in directory: URL, consumer: String, provider: String) -> Bool {
  FileManager.default.fileExists(atPath: directory.appending(path: "\(consumer)-\(provider).json").path)
}
