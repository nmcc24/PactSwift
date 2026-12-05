#if DEBUG

internal import CPactFFI
internal import Darwin

/// Read-only checks that the core still knows a server or a handle, and the test-only helpers that need the core's
/// C interface. Only tests use them, to prove that nothing leaks and nothing is freed twice. They live here because
/// the test target cannot import CPactFFI, and importing it would need a Package.swift change. Tests reach them with
/// `@testable import`, so they exist in debug builds only. `PactSwiftTests` uses the `package` ``CleanupReport``
/// instead.
enum FFIProbe {
  /// Whether the core still knows a mock server on `port`. `shutdown()` removes it before the port is closed. On a
  /// registered port each call stores one more copy of the mismatches text in the server, freed at cleanup.
  @PactCoreActor static func isRegistered(port: UInt16) -> Bool {
    unsafe pactffi_mock_server_mismatches(Int32(port)) != nil
  }

  @PactCoreActor static func handleExists(_ raw: UInt16) -> Bool {
    pactffi_handle_get_pact_spec_version(raw) != PactSpecification_Unknown
  }
}

#if os(macOS)
extension FFIProbe {
  /// Whether the Thread Sanitizer runtime is loaded (`swift test --sanitize=thread`). Under Thread Sanitizer the
  /// child process of an exit test aborts at startup, whatever its body, because the sanitizer runtime is not
  /// loaded into it early enough. Tests disable their exit tests when this is true; see `Documentation/RELEASING.md`,
  /// "Thread Sanitizer".
  static let threadSanitizerIsLoaded = unsafe dlsym(UnsafeMutableRawPointer(bitPattern: -2), "__tsan_init") != nil
}
#endif

extension FFIProbe {
  /// A handle number the core has freed, so it no longer knows it.
  @PactCoreActor static func freedHandle() -> UInt16 {
    let raw = unsafe pactffi_new_pact("probe", "probe")
    _ = pactffi_free_pact_handle(raw)
    return raw
  }
}

extension FFIProbe {
  /// Makes the core set its last error on this thread and leaves it unread: provider-state parameters
  /// `invalidJSON` on a throwaway interaction. Only tests use it, to check that a stale message neither hides nor
  /// stands in for the message of a later failure.
  @PactCoreActor static func leaveUnreadCoreError(invalidJSON: String) {
    let raw = unsafe pactffi_new_pact("probe", "probe")
    let interaction = unsafe pactffi_new_interaction(raw, "probe")
    _ = unsafe pactffi_given_with_params(interaction, "probe", invalidJSON)
    _ = pactffi_free_pact_handle(raw)
  }
}

extension PactHandle {
  /// Wraps a raw handle the core may not know. Only tests use it, to reach the failure paths.
  init(adopting raw: UInt16) {
    self.raw = raw
  }
}

extension FFIProbe {
  /// The QoS classes of the core's tokio worker threads (`tokio-rt-worker`), read from every thread of this
  /// process. Empty before the core has built its runtime. Only tests use it.
  static func coreWorkerQoS() -> [UInt32] {
    var list: thread_act_array_t?
    var count: mach_msg_type_number_t = 0
    guard unsafe task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let threads = unsafe list else {
      return []
    }
    defer {
      for index in 0..<Int(count) { _ = unsafe mach_port_deallocate(mach_task_self_, threads[index]) }
      _ = unsafe vm_deallocate(
        mach_task_self_,
        vm_address_t(UInt(bitPattern: threads)),
        vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
    }
    var classes: [UInt32] = []
    for index in 0..<Int(count) {
      guard let thread = unsafe pthread_from_mach_thread_np(threads[index]) else { continue }
      var name = [CChar](repeating: 0, count: 64)
      guard unsafe pthread_getname_np(thread, &name, name.count) == 0 else { continue }
      let text = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
      guard text == "tokio-rt-worker" else { continue }
      var qos = QOS_CLASS_UNSPECIFIED
      var relative: Int32 = 0
      guard unsafe pthread_get_qos_class_np(thread, &qos, &relative) == 0 else { continue }
      classes.append(qos.rawValue)
    }
    return classes
  }
}

#endif
