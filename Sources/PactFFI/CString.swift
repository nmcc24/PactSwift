internal import CPactFFI
internal import Darwin

// Every pointer in this file lives inside a closure or is copied into a String before the
// function returns. No pointer escapes.

/// Runs `body` with `s` as a NUL-terminated C string.
///
/// Swift strings may contain `"\0"`, and the core would silently stop reading at it, so such a
/// string is rejected with ``FFIError/invalidCString(argument:)``.
func withCString<R>(
  _ s: String,
  argument: String,
  _ body: (UnsafePointer<CChar>) throws(FFIError) -> R
) throws(FFIError) -> R {
  guard !s.utf8.contains(0) else { throw .invalidCString(argument: argument) }
  return try s.withCString(body)
}

/// Like ``withCString(_:argument:_:)``, but passes `nil` for a `nil` string.
func withOptionalCString<R>(
  _ s: String?,
  argument: String,
  _ body: (UnsafePointer<CChar>?) throws(FFIError) -> R
) throws(FFIError) -> R {
  guard let s else { return try body(nil) }
  return try unsafe withCString(s, argument: argument) { (pointer) throws(FFIError) -> R in
    try unsafe body(pointer)
  }
}

func withCString<R>(
  _ a: String, argument aName: String,
  _ b: String, argument bName: String,
  _ body: (UnsafePointer<CChar>, UnsafePointer<CChar>) throws(FFIError) -> R
) throws(FFIError) -> R {
  try unsafe withCString(a, argument: aName) { (pa) throws(FFIError) -> R in
    try unsafe withCString(b, argument: bName) { (pb) throws(FFIError) -> R in
      try unsafe body(pa, pb)
    }
  }
}

func withCString<R>(
  _ a: String, argument aName: String,
  _ b: String, argument bName: String,
  _ c: String, argument cName: String,
  _ body: (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>) throws(FFIError) -> R
) throws(FFIError) -> R {
  try unsafe withCString(a, argument: aName, b, argument: bName) { (pa, pb) throws(FFIError) -> R in
    try unsafe withCString(c, argument: cName) { (pc) throws(FFIError) -> R in
      try unsafe body(pa, pb, pc)
    }
  }
}

func withCString<R>(
  _ a: String, argument aName: String,
  _ b: String, argument bName: String,
  _ c: String, argument cName: String,
  _ d: String, argument dName: String,
  _ body: (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>) throws(FFIError) -> R
) throws(FFIError) -> R {
  try unsafe withCString(a, argument: aName, b, argument: bName, c, argument: cName) { (pa, pb, pc) throws(FFIError) -> R in
    try unsafe withCString(d, argument: dName) { (pd) throws(FFIError) -> R in
      try unsafe body(pa, pb, pc, pd)
    }
  }
}

/// Runs `body` with `strings` as a C array of NUL-terminated strings and its length. The pointer is never NULL,
/// even for an empty array. The core does not require that (it reads nothing when the length is 0); it keeps
/// one code path. The array ends with an extra NULL entry that the length does not count. The copies are freed
/// when `body` returns.
func withCStringArray<R>(
  _ strings: [String],
  argument: String,
  _ body: (UnsafePointer<UnsafePointer<CChar>?>, UInt16) throws(FFIError) -> R
) throws(FFIError) -> R {
  guard strings.count <= Int(UInt16.max) else { throw .tooManyValues(argument: argument, count: strings.count) }
  guard !strings.contains(where: { $0.utf8.contains(0) }) else { throw .invalidCString(argument: argument) }

  let copies = unsafe strings.map { (string) in unsafe strdup(string) }
  defer {
    for copy in unsafe copies { unsafe free(copy) }
  }
  if unsafe copies.contains(where: { (copy) in unsafe copy == nil }) {
    preconditionFailure("out of memory copying a C string")
  }
  var pointers = unsafe copies.map { (copy) in unsafe UnsafePointer<CChar>(copy) }
  unsafe pointers.append(nil)
  let count = UInt16(strings.count)
  return try unsafe pointers.withUnsafeBufferPointer { (buffer) throws(FFIError) -> R in
    // The array always holds the NULL entry, so it is never empty.
    guard let base = unsafe buffer.baseAddress else { preconditionFailure("the pointer array is empty") }
    return try unsafe body(base, count)
  }
}

/// Copies a string the core owns. It is never freed here: the mock server frees what
/// `pactffi_mock_server_mismatches` returns in `pactffi_cleanup_mock_server`.
@unsafe func copyBorrowedCString(_ p: UnsafePointer<CChar>?) -> String? {
  guard let p = unsafe p else { return nil }
  return unsafe String(cString: p)
}

/// Copies a string the caller owns, then frees it with `pactffi_string_delete`.
@unsafe func takeOwnedCString(_ p: UnsafeMutablePointer<CChar>?) -> String? {
  guard let p = unsafe p else { return nil }
  defer { unsafe pactffi_string_delete(p) }
  return unsafe String(cString: p)
}

/// Copies a string the caller owns, then frees it with `pactffi_string_delete`. The verifier's output functions
/// return a `const char *` that the caller frees; this name tells a reader at the call site which helper that is.
@unsafe func takeOwnedConstCString(_ p: UnsafePointer<CChar>?) -> String? {
  unsafe takeOwnedCString(UnsafeMutablePointer(mutating: p))
}
