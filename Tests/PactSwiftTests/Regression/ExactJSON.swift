import Foundation

/// What can go wrong when `ExactJSON` reads text or follows a location.
enum ExactJSONError: Error, Equatable, CustomStringConvertible {
  case syntax(String, offset: Int)
  case location(String)

  var description: String {
    switch self {
    case .syntax(let message, let offset): return "\(message) at byte \(offset)"
    case .location(let message): return message
    }
  }
}

/// A JSON value that keeps what `JSONDecoder` loses: the order of the members of an object, and the text of a
/// number, so `1.0` stays `1.0` and `1e3` stays `1e3`. The Pact core treats an integer and a float as different
/// values, so a request that replays an example from a pact file must send its numbers exactly as written.
enum ExactJSON: Sendable, Equatable {
  struct Member: Sendable, Equatable {
    var key: String
    var value: ExactJSON
  }

  case object([Member])
  case array([ExactJSON])
  case string(String)
  /// The number as it was written.
  case number(String)
  case bool(Bool)
  case null

  /// Reads RFC 8259 JSON, `\uXXXX` escapes and surrogate pairs included.
  static func parse(_ data: Data) throws(ExactJSONError) -> ExactJSON {
    var parser = Parser(bytes: Array(data))
    parser.skipWhitespace()
    let value = try parser.value()
    parser.skipWhitespace()
    guard parser.atEnd else { throw .syntax("unexpected text after the value", offset: parser.position) }
    return value
  }

  /// The value without spaces. Strings escape `"`, `\` and control characters, and keep everything else as it is.
  var compactText: String {
    switch self {
    case .object(let members):
      let parts = members.map { Self.quote($0.key) + ":" + $0.value.compactText }
      return "{" + parts.joined(separator: ",") + "}"
    case .array(let items):
      return "[" + items.map { $0.compactText }.joined(separator: ",") + "]"
    case .string(let text):
      return Self.quote(text)
    case .number(let text):
      return text
    case .bool(let flag):
      return flag ? "true" : "false"
    case .null:
      return "null"
    }
  }

  private static func quote(_ text: String) -> String {
    var result = "\""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\"": result += "\\\""
      case "\\": result += "\\\\"
      default:
        if scalar.value < 0x20 {
          let digits = String(scalar.value, radix: 16)
          result += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
        } else {
          result.unicodeScalars.append(scalar)
        }
      }
    }
    return result + "\""
  }

  /// The first member of an object with this key.
  subscript(key: String) -> ExactJSON? {
    if case .object(let members) = self { return members.first { $0.key == key }?.value }
    return nil
  }

  var string: String? {
    if case .string(let text) = self { return text }
    return nil
  }

  var items: [ExactJSON]? {
    if case .array(let items) = self { return items }
    return nil
  }

  var members: [Member]? {
    if case .object(let members) = self { return members }
    return nil
  }

  /// The text of a number, as it was written.
  var numberText: String? {
    if case .number(let text) = self { return text }
    return nil
  }

  /// A number that is a whole number in `Int` range.
  var int: Int? { numberText.flatMap { Int($0) } }

  /// The text of a string, a number or a boolean, or of each such element of an array. The Pact core writes a
  /// header or query value as one text or as a list of texts.
  var texts: [String] {
    switch self {
    case .string(let text): return [text]
    case .number(let text): return [text]
    case .bool(let flag): return [flag ? "true" : "false"]
    case .array(let items): return items.flatMap { $0.texts }
    case .object, .null: return []
    }
  }

  /// A copy with the value at `steps` replaced. An empty list of steps replaces the whole value.
  func replacing(at steps: [Golden.Step], with replacement: ExactJSON) throws(ExactJSONError) -> ExactJSON {
    try replacingSlice(steps[...], with: replacement)
  }

  private func replacingSlice(
    _ steps: ArraySlice<Golden.Step>,
    with replacement: ExactJSON
  ) throws(ExactJSONError) -> ExactJSON {
    guard let step = steps.first else { return replacement }
    let rest = steps.dropFirst()
    switch (step, self) {
    case (.key(let key), .object(var members)):
      guard let position = members.firstIndex(where: { $0.key == key }) else {
        throw .location("there is no key '\(key)'")
      }
      let changed = try members[position].value.replacingSlice(rest, with: replacement)
      members[position].value = changed
      return .object(members)
    case (.index(let index), .array(var items)):
      guard items.indices.contains(index) else { throw .location("there is no element \(index)") }
      let changed = try items[index].replacingSlice(rest, with: replacement)
      items[index] = changed
      return .array(items)
    default:
      throw .location("cannot follow \(step) into \(compactText)")
    }
  }
}

private struct Parser {
  let bytes: [UInt8]
  var position = 0

  init(bytes: [UInt8]) {
    self.bytes = bytes
  }

  var atEnd: Bool { position >= bytes.count }

  var peek: UInt8? { position < bytes.count ? bytes[position] : nil }

  mutating func skipWhitespace() {
    while let byte = peek, byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
      position += 1
    }
  }

  mutating func expect(_ byte: UInt8, _ name: String) throws(ExactJSONError) {
    guard peek == byte else { throw .syntax("expected \(name)", offset: position) }
    position += 1
  }

  mutating func value() throws(ExactJSONError) -> ExactJSON {
    guard let byte = peek else { throw .syntax("unexpected end of the text", offset: position) }
    switch byte {
    case UInt8(ascii: "{"): return try object()
    case UInt8(ascii: "["): return try array()
    case UInt8(ascii: "\""):
      let text = try string()
      return .string(text)
    case UInt8(ascii: "t"):
      try literal("true")
      return .bool(true)
    case UInt8(ascii: "f"):
      try literal("false")
      return .bool(false)
    case UInt8(ascii: "n"):
      try literal("null")
      return .null
    default: return try number()
    }
  }

  mutating func literal(_ text: String) throws(ExactJSONError) {
    let expected = Array(text.utf8)
    guard position + expected.count <= bytes.count,
      Array(bytes[position..<position + expected.count]) == expected
    else {
      throw .syntax("expected \(text)", offset: position)
    }
    position += expected.count
  }

  mutating func object() throws(ExactJSONError) -> ExactJSON {
    position += 1
    var members: [ExactJSON.Member] = []
    skipWhitespace()
    if peek == UInt8(ascii: "}") {
      position += 1
      return .object(members)
    }
    while true {
      skipWhitespace()
      guard peek == UInt8(ascii: "\"") else { throw .syntax("expected a key", offset: position) }
      let key = try string()
      skipWhitespace()
      try expect(UInt8(ascii: ":"), "':'")
      skipWhitespace()
      let member = try value()
      members.append(ExactJSON.Member(key: key, value: member))
      skipWhitespace()
      if peek == UInt8(ascii: ",") {
        position += 1
        continue
      }
      try expect(UInt8(ascii: "}"), "',' or '}'")
      return .object(members)
    }
  }

  mutating func array() throws(ExactJSONError) -> ExactJSON {
    position += 1
    var items: [ExactJSON] = []
    skipWhitespace()
    if peek == UInt8(ascii: "]") {
      position += 1
      return .array(items)
    }
    while true {
      skipWhitespace()
      items.append(try value())
      skipWhitespace()
      if peek == UInt8(ascii: ",") {
        position += 1
        continue
      }
      try expect(UInt8(ascii: "]"), "',' or ']'")
      return .array(items)
    }
  }

  mutating func string() throws(ExactJSONError) -> String {
    position += 1
    var buffer: [UInt8] = []
    while true {
      guard let byte = peek else { throw .syntax("the string is not closed", offset: position) }
      position += 1
      switch byte {
      case UInt8(ascii: "\""):
        guard let text = String(bytes: buffer, encoding: .utf8) else {
          throw .syntax("the string is not UTF-8", offset: position)
        }
        return text
      case UInt8(ascii: "\\"):
        try escape(into: &buffer)
      case 0..<0x20:
        throw .syntax("a control character in a string", offset: position - 1)
      default:
        buffer.append(byte)
      }
    }
  }

  mutating func escape(into buffer: inout [UInt8]) throws(ExactJSONError) {
    guard let byte = peek else { throw .syntax("the escape is not finished", offset: position) }
    position += 1
    switch byte {
    case UInt8(ascii: "\""): buffer.append(0x22)
    case UInt8(ascii: "\\"): buffer.append(0x5C)
    case UInt8(ascii: "/"): buffer.append(0x2F)
    case UInt8(ascii: "b"): buffer.append(0x08)
    case UInt8(ascii: "f"): buffer.append(0x0C)
    case UInt8(ascii: "n"): buffer.append(0x0A)
    case UInt8(ascii: "r"): buffer.append(0x0D)
    case UInt8(ascii: "t"): buffer.append(0x09)
    case UInt8(ascii: "u"):
      var code = try hexadecimal4()
      if (0xD800..<0xDC00).contains(code) {
        guard position + 1 < bytes.count, bytes[position] == UInt8(ascii: "\\"),
          bytes[position + 1] == UInt8(ascii: "u")
        else {
          throw .syntax("a high surrogate without a low surrogate", offset: position)
        }
        position += 2
        let low = try hexadecimal4()
        guard (0xDC00..<0xE000).contains(low) else {
          throw .syntax("a high surrogate without a low surrogate", offset: position)
        }
        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
      } else if (0xDC00..<0xE000).contains(code) {
        throw .syntax("a low surrogate without a high surrogate", offset: position)
      }
      guard let scalar = Unicode.Scalar(code) else { throw .syntax("not a character", offset: position) }
      buffer.append(contentsOf: Array(String(Character(scalar)).utf8))
    default:
      throw .syntax("an unknown escape", offset: position - 1)
    }
  }

  mutating func hexadecimal4() throws(ExactJSONError) -> UInt32 {
    guard position + 4 <= bytes.count else { throw .syntax("a short \\u escape", offset: position) }
    var result: UInt32 = 0
    for _ in 0..<4 {
      let byte = bytes[position]
      let digit: UInt32
      switch byte {
      case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = UInt32(byte - UInt8(ascii: "0"))
      case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = UInt32(byte - UInt8(ascii: "a")) + 10
      case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = UInt32(byte - UInt8(ascii: "A")) + 10
      default: throw .syntax("not a hexadecimal digit", offset: position)
      }
      result = result * 16 + digit
      position += 1
    }
    return result
  }

  mutating func skipDigits() -> Int {
    var count = 0
    while let byte = peek, byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") {
      position += 1
      count += 1
    }
    return count
  }

  mutating func number() throws(ExactJSONError) -> ExactJSON {
    let start = position
    if peek == UInt8(ascii: "-") { position += 1 }
    let integerStart = position
    guard skipDigits() > 0 else { throw .syntax("expected a value", offset: start) }
    if position - integerStart > 1, bytes[integerStart] == UInt8(ascii: "0") {
      throw .syntax("a number with a leading zero", offset: integerStart)
    }
    if peek == UInt8(ascii: ".") {
      position += 1
      guard skipDigits() > 0 else { throw .syntax("digits are missing after '.'", offset: position) }
    }
    if peek == UInt8(ascii: "e") || peek == UInt8(ascii: "E") {
      position += 1
      if peek == UInt8(ascii: "+") || peek == UInt8(ascii: "-") { position += 1 }
      guard skipDigits() > 0 else { throw .syntax("digits are missing in the exponent", offset: position) }
    }
    guard let text = String(bytes: bytes[start..<position], encoding: .utf8) else {
      throw .syntax("the number is not UTF-8", offset: start)
    }
    return .number(text)
  }
}
