import CPactFFI
import Dispatch

/// A provider state of an interaction. `paramsJSON`, when set, is a JSON object.
package struct ProviderStatePayload: Sendable, Hashable {
  package var name: String
  package var paramsJSON: String?

  package init(name: String, paramsJSON: String? = nil) {
    self.name = name
    self.paramsJSON = paramsJSON
  }
}

/// A query parameter or header. Each value is plain text or integration JSON; a `nil` query
/// value declares a parameter without a value.
package struct ParameterPayload: Sendable, Hashable {
  package var name: String
  package var values: [String?]

  package init(name: String, values: [String?]) {
    self.name = name
    self.values = values
  }
}

/// A body: `contents` is plain text or integration JSON, `contentType` defaults to the core's.
package struct BodyPayload: Sendable, Hashable {
  package var contentType: String?
  package var contents: String

  package init(contentType: String? = nil, contents: String) {
    self.contentType = contentType
    self.contents = contents
  }
}

package struct RequestPayload: Sendable, Hashable {
  package var method: String
  /// Plain text or integration JSON.
  package var path: String
  package var query: [ParameterPayload]
  package var headers: [ParameterPayload]
  package var body: BodyPayload?

  package init(
    method: String,
    path: String,
    query: [ParameterPayload] = [],
    headers: [ParameterPayload] = [],
    body: BodyPayload? = nil
  ) {
    self.method = method
    self.path = path
    self.query = query
    self.headers = headers
    self.body = body
  }
}

package struct ResponsePayload: Sendable, Hashable {
  package var status: UInt16
  package var headers: [ParameterPayload]
  package var body: BodyPayload?

  package init(status: UInt16, headers: [ParameterPayload] = [], body: BodyPayload? = nil) {
    self.status = status
    self.headers = headers
    self.body = body
  }
}

package struct InteractionPayload: Sendable, Hashable {
  package var description: String
  package var providerStates: [ProviderStatePayload]
  package var request: RequestPayload
  package var response: ResponsePayload

  package init(
    description: String,
    providerStates: [ProviderStatePayload] = [],
    request: RequestPayload,
    response: ResponsePayload
  ) {
    self.description = description
    self.providerStates = providerStates
    self.request = request
    self.response = response
  }
}

/// A pact being built in the core. It owns its handle until ``start(tls:)`` hands it to the
/// running server, and it is not copyable, so there is never a second owner to free it.
///
/// All of its core calls run on ``PactCoreActor``. A handle is created only on the actor (its `init` is isolated) and
/// is not `Sendable`, so it cannot leave it. Its `deinit` checks the queue at run time, because a struct cannot
/// isolate a `deinit`.
package struct PactHandle: ~Copyable {
  /// 0 is a valid handle.
  let raw: UInt16

  /// `pactSwiftVersion` is written into the pact file as `metadata.pactSwift.version`.
  @PactCoreActor
  package init(consumer: String, provider: String, pactSwiftVersion: String) throws(FFIError) {
    PactLogging.bootstrap()
    let handle = try unsafe withCString(consumer, argument: "consumer", provider, argument: "provider") {
      (c, p) throws(FFIError) -> UInt16 in
      unsafe pactffi_new_pact(c, p)
    }
    // Free the local on failure: that never depends on a deinit running for a throwing init.
    do throws(FFIError) {
      guard pactffi_with_specification(handle, PactSpecification_V3) else {
        throw .pactRejected(
          function: "pactffi_with_specification",
          message: "the pact specification V3 was rejected"
        )
      }
      let stored = try unsafe withCString(
        "pactSwift", argument: "namespace",
        "version", argument: "name",
        pactSwiftVersion, argument: "pactSwiftVersion"
      ) { (namespace, name, value) throws(FFIError) -> Bool in
        unsafe pactffi_with_pact_metadata(handle, namespace, name, value)
      }
      guard stored else {
        throw .pactRejected(
          function: "pactffi_with_pact_metadata",
          message: "the pact metadata was rejected"
        )
      }
    } catch {
      Self.release(handle)
      throw error
    }
    self.raw = handle
  }

  // The with_*, given and response_status calls never set the core's LAST_ERROR and the core never
  // clears it, so their messages are the header text only. given_with_params sets it for bad
  // parameters. create_mock_server_for_transport and write_pact_file set it only when the core
  // panics: their real failures ("Address already in use", the write error) go to the core's log,
  // so their messages are normally the header text too. All three are still read, for the panics.

  /// Adds an interaction, in a fixed order, so the FFI calls and the pact file are deterministic.
  ///
  /// The core silently replaces an interaction that has the same description. The caller must
  /// reject duplicates before calling this.
  ///
  /// Every string is checked for NUL characters, and header values for `nil`, before the core is
  /// called, so those errors leave no interaction behind. After any other error from this
  /// function the handle may hold a half-built interaction and should be dropped.
  @PactCoreActor
  package func add(_ interaction: InteractionPayload) throws(FFIError) {
    let raw = self.raw
    let name = interaction.description
    try Self.validate(interaction)

    // An interaction handle is the pact handle in the high 16 bits and a 1-based index in the low
    // 16 bits. On failure the core returns the pact handle with index 0, which is not 0 overall.
    let handle = try unsafe withCString(name, argument: "description") { (d) throws(FFIError) -> UInt32 in
      unsafe pactffi_new_interaction(raw, d)
    }
    guard UInt16(truncatingIfNeeded: handle) != 0 else {
      throw .interactionRejected(
        function: "pactffi_new_interaction",
        interaction: name,
        message: "the core did not create the interaction"
      )
    }

    for state in interaction.providerStates {
      try Self.addProviderState(state, to: handle, interaction: name)
    }

    let request = interaction.request
    let requestAccepted = try unsafe withCString(
      request.method, argument: "request method",
      request.path, argument: "request path"
    ) { (method, path) throws(FFIError) -> Bool in
      unsafe pactffi_with_request(handle, method, path)
    }
    try Self.require(requestAccepted, "pactffi_with_request", interaction: name)

    for parameter in request.query {
      for (index, value) in parameter.values.enumerated() {
        let accepted = try unsafe withCString(parameter.name, argument: "query parameter name") {
          (n) throws(FFIError) -> Bool in
          try unsafe withOptionalCString(value, argument: "query parameter value") { (v) throws(FFIError) -> Bool in
            unsafe pactffi_with_query_parameter_v2(handle, n, index, v)
          }
        }
        try Self.require(accepted, "pactffi_with_query_parameter_v2", interaction: name)
      }
    }
    try Self.addHeaders(request.headers, part: InteractionPart_Request, to: handle, interaction: name)
    try Self.addBody(request.body, part: InteractionPart_Request, to: handle, interaction: name)

    let response = interaction.response
    try Self.require(pactffi_response_status(handle, response.status), "pactffi_response_status", interaction: name)
    try Self.addHeaders(response.headers, part: InteractionPart_Response, to: handle, interaction: name)
    try Self.addBody(response.body, part: InteractionPart_Response, to: handle, interaction: name)
  }

  /// Starts a mock server on a port the OS picks on 127.0.0.1, and hands the handle to it.
  ///
  /// This is `consuming`: adding to the handle after this call does not compile, and the running
  /// server has no `add`.
  @PactCoreActor
  package consuming func start(tls: Bool) throws(FFIError) -> RunningServer {
    try start(address: "127.0.0.1", port: 0, transport: tls ? "https" : "http")
  }

  @PactCoreActor
  consuming func start(address: String, port: UInt16, transport: String) throws(FFIError) -> RunningServer {
    let raw = self.raw
    // Older lines out, so that only this start's lines are read below. Starts run one at a time on this executor.
    // Before clearing the core's last error, so that nothing runs between the clear and the start but the start.
    _ = CoreLog.drainGlobal()
    FFIError.clearCoreMessage()
    let result: Int32
    do throws(FFIError) {
      result = try unsafe withCString(address, argument: "address", transport, argument: "transport") {
        (a, t) throws(FFIError) -> Int32 in
        unsafe pactffi_create_mock_server_for_transport(raw, a, port, t, nil)
      }
    } catch {
      // A method that can discard self must consume it on every path. Consuming runs the
      // deinit, which frees the handle.
      _ = consume self
      throw error
    }
    guard result > 0, result <= Int32(UInt16.max) else {
      let message = FFIError.coreMessage()
      let coreReason = CoreLog.startReason(in: CoreLog.drainGlobal())
      let error = FFIError.startFailure(code: result, message: message, coreReason: coreReason)
      _ = consume self
      throw error
    }
    let server = RunningServer(port: UInt16(result), pact: raw, tls: transport == "https")
    // The server owns the handle now.
    discard self
    return server
  }

  /// Drops the handle without freeing it. Only tests use this, for a handle the core has already
  /// freed, so that the deinit does not free it a second time.
  consuming func abandon() {
    discard self
  }

  deinit {
    Self.freeOnCoreQueue(raw)
  }

  /// Frees a handle that is not wrapped in a `PactHandle`.
  @PactCoreActor
  static func release(_ raw: UInt16) {
    freeOnCoreQueue(raw)
  }

  /// A `deinit` cannot be isolated, so the queue is checked at run time here.
  private static func freeOnCoreQueue(_ raw: UInt16) {
    dispatchPrecondition(condition: .onQueue(PactCoreActor.queue))
    if pactffi_free_pact_handle(raw) != 0 {
      PactLogging.error("pactffi_free_pact_handle did not find pact handle \(raw)")
    }
  }

  private static func validate(_ interaction: InteractionPayload) throws(FFIError) {
    func check(_ text: String?, _ argument: String) throws(FFIError) {
      if let text, text.utf8.contains(0) { throw .invalidCString(argument: argument) }
    }
    func check(_ parameters: [ParameterPayload], _ kind: String, nilAllowed: Bool) throws(FFIError) {
      for parameter in parameters {
        try check(parameter.name, "\(kind) name")
        for value in parameter.values {
          if value == nil, !nilAllowed {
            throw .interactionRejected(
              function: "pactffi_with_header_v2",
              interaction: interaction.description,
              message: "header '\(parameter.name)' has a nil value; a header value is required"
            )
          }
          try check(value, "\(kind) value")
        }
      }
    }
    try check(interaction.description, "description")
    for state in interaction.providerStates {
      try check(state.name, "provider state")
      try check(state.paramsJSON, "provider state parameters")
    }
    let request = interaction.request
    try check(request.method, "request method")
    try check(request.path, "request path")
    try check(request.query, "query parameter", nilAllowed: true)
    try check(request.headers, "header", nilAllowed: false)
    try check(request.body?.contentType, "content type")
    try check(request.body?.contents, "body")
    let response = interaction.response
    try check(response.headers, "header", nilAllowed: false)
    try check(response.body?.contentType, "content type")
    try check(response.body?.contents, "body")
  }

  private static func require(_ accepted: Bool, _ function: String, interaction: String) throws(FFIError) {
    guard accepted else {
      throw .interactionRejected(
        function: function,
        interaction: interaction,
        message: "the core returned false: the pact can no longer be modified or an argument was invalid"
      )
    }
  }

  @PactCoreActor
  private static func addProviderState(
    _ state: ProviderStatePayload,
    to handle: UInt32,
    interaction: String
  ) throws(FFIError) {
    guard let params = state.paramsJSON else {
      let accepted = try unsafe withCString(state.name, argument: "provider state") { (n) throws(FFIError) -> Bool in
        unsafe pactffi_given(handle, n)
      }
      try require(accepted, "pactffi_given", interaction: interaction)
      return
    }
    FFIError.clearCoreMessage()
    let code = try unsafe withCString(
      state.name, argument: "provider state",
      params, argument: "provider state parameters"
    ) { (n, p) throws(FFIError) -> Int32 in
      unsafe pactffi_given_with_params(handle, n, p)
    }
    switch code {
    case 0:
      return
    case 2:
      throw .invalidProviderStateParameters(
        interaction: interaction,
        message: FFIError.compose("the parameters are not valid JSON", FFIError.coreMessage())
      )
    default:
      throw .interactionRejected(
        function: "pactffi_given_with_params",
        interaction: interaction,
        message: FFIError.compose(
          code == 1 ? "the pact can no longer be modified" : "a string argument was invalid (code \(code))",
          FFIError.coreMessage()
        )
      )
    }
  }

  @PactCoreActor
  private static func addHeaders(
    _ headers: [ParameterPayload],
    part: InteractionPart,
    to handle: UInt32,
    interaction: String
  ) throws(FFIError) {
    for header in headers {
      for (index, value) in header.values.enumerated() {
        // validate(_:) rejected nil header values before the core was called.
        guard let value else { continue }
        let accepted = try unsafe withCString(
          header.name, argument: "header name",
          value, argument: "header value"
        ) { (n, v) throws(FFIError) -> Bool in
          unsafe pactffi_with_header_v2(handle, part, n, index, v)
        }
        try require(accepted, "pactffi_with_header_v2", interaction: interaction)
      }
    }
  }

  @PactCoreActor
  private static func addBody(
    _ body: BodyPayload?,
    part: InteractionPart,
    to handle: UInt32,
    interaction: String
  ) throws(FFIError) {
    guard let body else { return }
    let accepted = try unsafe withOptionalCString(body.contentType, argument: "content type") {
      (type) throws(FFIError) -> Bool in
      try unsafe withCString(body.contents, argument: "body") { (contents) throws(FFIError) -> Bool in
        unsafe pactffi_with_body(handle, part, type, contents)
      }
    }
    try require(accepted, "pactffi_with_body", interaction: interaction)
  }
}

@available(*, unavailable)
extension PactHandle: Sendable {}
