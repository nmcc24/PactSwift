import Foundation

/// A parsed JSON value, for assertions on the shape of generated examples.
enum TestJSON: Decodable, Equatable {
  case string(String), number(Double), bool(Bool), null
  case array([TestJSON]), object([String: TestJSON])

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let flag = try? container.decode(Bool.self) {
      self = .bool(flag)
    } else if let number = try? container.decode(Double.self) {
      self = .number(number)
    } else if let text = try? container.decode(String.self) {
      self = .string(text)
    } else if let items = try? container.decode([TestJSON].self) {
      self = .array(items)
    } else {
      self = .object(try container.decode([String: TestJSON].self))
    }
  }

  static func parse(_ text: String) throws -> TestJSON {
    try JSONDecoder().decode(TestJSON.self, from: Data(text.utf8))
  }

  subscript(key: String) -> TestJSON? {
    if case .object(let members) = self { return members[key] }
    return nil
  }

  var string: String? {
    if case .string(let text) = self { return text }
    return nil
  }

  var number: Double? {
    if case .number(let number) = self { return number }
    return nil
  }

  var bool: Bool? {
    if case .bool(let flag) = self { return flag }
    return nil
  }

  var items: [TestJSON]? {
    if case .array(let items) = self { return items }
    return nil
  }

  var keys: Set<String> {
    if case .object(let members) = self { return Set(members.keys) }
    return []
  }
}
