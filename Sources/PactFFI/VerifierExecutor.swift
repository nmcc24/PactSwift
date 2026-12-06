import CPactFFI
import Dispatch

/// Runs one provider verification. `pactffi_verifier_execute` blocks its thread for the whole verification: it
/// calls `block_on` on the core's one process-wide multi-threaded tokio runtime (the one its mock servers also
/// use) and waits while the core calls the provider (and the broker). So the whole verification is one
/// synchronous method of this actor, whose executor is a serial queue created for this verification alone:
/// - it never runs on Swift's cooperative pool, because the method is isolated to this actor and checks that it
///   runs on its own queue;
/// - it never runs on `PactCoreActor`'s queue, so mock-server calls never queue behind it. The verifier code in
///   the core takes neither `MANAGER` nor `PACT_HANDLES`, which only the mock-server functions use;
/// - parallel verifications get parallel queues. Each blocks one thread of its own and shares the core's tokio
///   workers with the other verifications and the mock servers.
/// The queue is at default QoS, the QoS of the tokio workers it waits on, as for `PactCoreActor`. The core has no
/// way to stop a verification in progress, so nothing here reacts to task cancellation.
package actor VerifierExecutor {
  private let queue: DispatchSerialQueue

  package init() {
    queue = DispatchSerialQueue(label: "pactswift.verifier", qos: .default, autoreleaseFrequency: .workItem)
  }

  package nonisolated var unownedExecutor: UnownedSerialExecutor {
    unsafe queue.asUnownedSerialExecutor()
  }

  /// Creates the verifier, makes every call of `plan` in order, runs it, reads its output and frees it.
  /// `application` and `version` name the library to the core.
  package func execute(
    _ plan: VerifierPlan, application: String, version: String
  ) throws(FFIError) -> VerifierOutcome {
    // The compiler enforces only isolation. Without `unownedExecutor` the actor would fall back to Swift's
    // default executor and everything would still compile; this line then stops every verification instead.
    dispatchPrecondition(condition: .onQueue(queue))
    PactLogging.bootstrap()

    FFIError.clearCoreMessage()
    let created = try unsafe withCString(
      application, argument: "application", version, argument: "version"
    ) { (n, v) throws(FFIError) -> OpaquePointer? in
      unsafe pactffi_verifier_new_for_application(n, v)
    }
    // The core returns NULL only after a caught panic.
    guard let handle = unsafe created else { throw .verifierUnavailable(message: FFIError.coreMessage()) }
    defer { unsafe pactffi_verifier_shutdown(handle) }

    for call in plan.calls {
      try unsafe Self.apply(call, to: handle)
    }

    // Every function of the core catches a panic and returns its error value, which for `execute` is 1, the code
    // of a failed verification. The panic's text is in the thread-local last error, read here on the same thread.
    FFIError.clearCoreMessage()
    let code = unsafe pactffi_verifier_execute(handle)
    let coreMessage = FFIError.coreMessage()

    let output = unsafe takeOwnedConstCString(pactffi_verifier_output(handle, 1))
    let json = unsafe takeOwnedConstCString(pactffi_verifier_json(handle))
    // The core keeps the run's ERROR lines under `verify:<provider>` in its in-memory log; nothing reads them, and
    // they would stay for the life of the process. The string is ours to free.
    _ = unsafe takeOwnedConstCString(pactffi_verifier_logs(handle))
    return VerifierOutcome(code: code, output: output, json: json, coreMessage: coreMessage)
  }

  /// Makes the one core call that `call` stands for, and nothing else.
  @unsafe private static func apply(_ call: VerifierCall, to handle: OpaquePointer) throws(FFIError) {
    switch call {
    case .setProviderInfo(let name, let scheme, let host, let port, let path):
      try unsafe withOptionalCString(name, argument: "name") { (n) throws(FFIError) -> Void in
        try unsafe withOptionalCString(scheme, argument: "scheme") { (s) throws(FFIError) -> Void in
          try unsafe withOptionalCString(host, argument: "host") { (h) throws(FFIError) -> Void in
            try unsafe withOptionalCString(path, argument: "path") { (p) throws(FFIError) -> Void in
              unsafe pactffi_verifier_set_provider_info(handle, n, s, h, port, p)
            }
          }
        }
      }

    case .addFileSource(let file):
      try unsafe withCString(file, argument: "file") { (f) throws(FFIError) -> Void in
        unsafe pactffi_verifier_add_file_source(handle, f)
      }

    case .addDirectorySource(let directory):
      try unsafe withCString(directory, argument: "directory") { (d) throws(FFIError) -> Void in
        unsafe pactffi_verifier_add_directory_source(handle, d)
      }

    case .urlSource(let url, let username, let password, let token):
      try unsafe withCString(url, argument: "url") { (u) throws(FFIError) -> Void in
        try unsafe withOptionalCString(username, argument: "username") { (n) throws(FFIError) -> Void in
          try unsafe withOptionalCString(password?.value, argument: "password") { (p) throws(FFIError) -> Void in
            try unsafe withOptionalCString(token?.value, argument: "token") { (t) throws(FFIError) -> Void in
              unsafe pactffi_verifier_url_source(handle, u, n, p, t)
            }
          }
        }
      }

    case .brokerSourceWithSelectors(
      let url, let username, let password, let token, let enablePending, let includeWIPPactsSince,
      let providerTags, let providerBranch, let consumerVersionSelectors, let consumerVersionTags):
      let code = try unsafe withCString(url, argument: "url") { (u) throws(FFIError) -> Int32 in
        try unsafe withOptionalCString(username, argument: "username") { (n) throws(FFIError) -> Int32 in
          try unsafe withOptionalCString(password?.value, argument: "password") { (p) throws(FFIError) -> Int32 in
            try unsafe withOptionalCString(token?.value, argument: "token") { (t) throws(FFIError) -> Int32 in
              try unsafe withOptionalCString(
                includeWIPPactsSince, argument: "include_wip_pacts_since"
              ) { (since) throws(FFIError) -> Int32 in
                try unsafe withOptionalCString(
                  providerBranch, argument: "provider_branch"
                ) { (b) throws(FFIError) -> Int32 in
                  try unsafe withCStringArray(
                    providerTags, argument: "provider_tags"
                  ) { (tags, tagCount) throws(FFIError) -> Int32 in
                    try unsafe withCStringArray(
                      consumerVersionSelectors, argument: "consumer_version_selectors"
                    ) { (selectors, selectorCount) throws(FFIError) -> Int32 in
                      try unsafe withCStringArray(
                        consumerVersionTags, argument: "consumer_version_tags"
                      ) { (versionTags, versionTagCount) throws(FFIError) -> Int32 in
                        unsafe pactffi_verifier_broker_source_with_selectors(
                          handle, u, n, p, t, enablePending ? 1 : 0, since, tags, tagCount, b,
                          selectors, selectorCount, versionTags, versionTagCount)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
      guard code == 0 else {
        throw .verifierRejected(function: "pactffi_verifier_broker_source_with_selectors", code: code)
      }

    case .setFilterInfo(let description, let state, let noState):
      try unsafe withOptionalCString(
        description, argument: "filter_description"
      ) { (d) throws(FFIError) -> Void in
        try unsafe withOptionalCString(state, argument: "filter_state") { (s) throws(FFIError) -> Void in
          unsafe pactffi_verifier_set_filter_info(handle, d, s, noState ? 1 : 0)
        }
      }

    case .setConsumerFilters(let consumers):
      try unsafe withCStringArray(
        consumers, argument: "consumer_filters"
      ) { (filters, count) throws(FFIError) -> Void in
        unsafe pactffi_verifier_set_consumer_filters(handle, filters, count)
      }

    case .setProviderState(let url, let teardown, let body):
      try unsafe withCString(url, argument: "url") { (u) throws(FFIError) -> Void in
        unsafe pactffi_verifier_set_provider_state(handle, u, teardown ? 1 : 0, body ? 1 : 0)
      }

    case .setVerificationOptions(let disableSSLVerification, let requestTimeoutMilliseconds):
      let code = unsafe pactffi_verifier_set_verification_options(
        handle, disableSSLVerification ? 1 : 0, CUnsignedLong(clamping: requestTimeoutMilliseconds))
      guard code == 0 else {
        throw .verifierRejected(function: "pactffi_verifier_set_verification_options", code: code)
      }

    case .setPublishOptions(let providerVersion, let buildURL, let providerTags, let providerBranch):
      let code = try unsafe withCString(
        providerVersion, argument: "provider_version"
      ) { (v) throws(FFIError) -> Int32 in
        try unsafe withOptionalCString(buildURL, argument: "build_url") { (u) throws(FFIError) -> Int32 in
          try unsafe withCStringArray(
            providerTags, argument: "provider_tags"
          ) { (tags, tagCount) throws(FFIError) -> Int32 in
            try unsafe withOptionalCString(
              providerBranch, argument: "provider_branch"
            ) { (b) throws(FFIError) -> Int32 in
              unsafe pactffi_verifier_set_publish_options(handle, v, u, tags, tagCount, b)
            }
          }
        }
      }
      guard code == 0 else {
        throw .verifierRejected(function: "pactffi_verifier_set_publish_options", code: code)
      }

    case .setColouredOutput(let coloured):
      let code = unsafe pactffi_verifier_set_coloured_output(handle, coloured ? 1 : 0)
      guard code == 0 else {
        throw .verifierRejected(function: "pactffi_verifier_set_coloured_output", code: code)
      }
    }
  }
}
