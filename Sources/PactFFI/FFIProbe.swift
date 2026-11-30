internal import CPactFFI

/// Read-only checks that the core still knows a server or a handle. Only tests use them, to prove
/// that nothing leaks and nothing is freed twice. They live here because the test target cannot
/// import CPactFFI, and importing it would need a Package.swift change. Tests reach them with
/// `@testable import`.
enum FFIProbe {
  static func serverExists(port: UInt16) -> Bool {
    unsafe pactffi_mock_server_mismatches(Int32(port)) != nil
  }

  static func handleExists(_ raw: UInt16) -> Bool {
    pactffi_handle_get_pact_spec_version(raw) != PactSpecification_Unknown
  }
}

extension FFIProbe {
  /// A handle number the core has freed, so it no longer knows it.
  static func freedHandle() -> UInt16 {
    let raw = unsafe pactffi_new_pact("probe", "probe")
    _ = pactffi_free_pact_handle(raw)
    return raw
  }
}

extension PactHandle {
  /// Wraps a raw handle the core may not know. Only tests use it, to reach the failure paths.
  init(adopting raw: UInt16) {
    self.raw = raw
  }
}
