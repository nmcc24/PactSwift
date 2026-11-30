internal import CPactFFI

/// The pinned Pact core that PactSwift links.
package enum PactCore {
  /// The version of the linked `pact_ffi`. The string is static and is never freed.
  package static var version: String { unsafe String(cString: pactffi_version()) }
}
