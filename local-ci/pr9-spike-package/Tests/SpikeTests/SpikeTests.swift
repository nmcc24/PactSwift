import Foundation
import Spike
import Testing

private func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
  await withCheckedContinuation { continuation in
    DispatchQueue(label: "spike.verifier").async { continuation.resume(returning: work()) }
  }
}

private func dump(_ name: String, _ r: SpikeResult) {
  print("SPIKE \(name): code=\(r.code) seconds=\(String(format: "%.2f", r.seconds))")
  print("SPIKE \(name) output>>>\n\(r.output)\n<<<")
  print("SPIKE \(name) json>>>\n\(r.json)\n<<<")
}

private func requests(_ name: String, _ stub: StubServer) async {
  for r in await stub.log.requests {
    print("SPIKE \(name) request: \(r.method) \(r.path) headers=\(r.headers.sorted { $0.key < $1.key }) body=\(r.text)")
  }
}

@Suite(.serialized) struct VerifierSpike {
  // S9-A: a file source passes; the stub compiles and serves.
  @Test func a_fileSource() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path])
        let r = await offPool { Spike.verify(config) }
        dump("a_fileSource", r); await requests("a_fileSource", stub)
        #expect(r.code == 0)
      }
    }
  }

  // S9-B: a status mismatch and a body mismatch: codes, output and JSON shape.
  @Test func b_mismatches() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      for (name, handler) in [("b_status", Pacts.provider(status: 500)),
                              ("b_body", Pacts.provider(body: #"{"id": "one", "name": "Mary"}"#))] {
        try await withStubServer(handler) { stub in
          let config = SpikeConfig(port: stub.port, files: [file.path])
          dump(name, await offPool { Spike.verify(config) })
        }
      }
    }
  }

  // S9-C: the provider-state request (body or query, setup only, before the interaction?), and states without a URL.
  @Test func c_providerState() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(states: [.init(name: "user 1 exists", paramsJSON: #"{"id": 1}"#)]),
                                 named: "user.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let withURL = SpikeConfig(port: stub.port, files: [file.path], stateURL: "http://127.0.0.1:\(stub.port)/provider-states")
        dump("c_withURL", await offPool { Spike.verify(withURL) }); await requests("c_withURL", stub)
      }
      try await withStubServer(Pacts.provider()) { stub in
        let noURL = SpikeConfig(port: stub.port, files: [file.path])
        dump("c_noURL", await offPool { Spike.verify(noURL) })
      }
    }
  }

  // S9-D: does a directory source filter by provider name? Does a file source?
  @Test func d_directory() async throws {
    try await withTemporaryDirectory { dir in
      _ = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      _ = try Pacts.write(Pacts.pact(provider: "OtherProvider", interactions: [.init(description: "other", path: "/other")]),
                          named: "other.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        for (name, provider) in [("d_named", Optional("VerifierTestProvider")), ("d_unnamed", nil)] {
          let config = SpikeConfig(port: stub.port, name: provider, dirs: [dir.path])
          dump(name, await offPool { Spike.verify(config) })
        }
        let file = SpikeConfig(port: stub.port, name: nil, files: [dir.appending(path: "user.json").path])
        dump("d_fileUnnamed", await offPool { Spike.verify(file) })
      }
    }
  }

  // S9-E: an empty directory.
  @Test func e_emptyDirectory() async throws {
    try await withTemporaryDirectory { dir in
      let config = SpikeConfig(port: 1, dirs: [dir.path])
      dump("e_empty", await offPool { Spike.verify(config) })
    }
  }

  // S9-E2 (extra, not in the brief): does set_no_pacts_is_error(1) turn the empty and unnamed-directory runs into failures?
  @Test func e2_noPactsIsError() async throws {
    try await withTemporaryDirectory { empty in
      try await withTemporaryDirectory { dir in
        let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
        try await withStubServer(Pacts.provider()) { stub in
          let runs: [(String, SpikeConfig)] = [
            ("e2_emptyDefault", SpikeConfig(port: stub.port, dirs: [empty.path])),
            ("e2_emptyIsError", SpikeConfig(port: stub.port, dirs: [empty.path])),
            ("e2_emptyNotError", SpikeConfig(port: stub.port, dirs: [empty.path])),
            ("e2_unnamedDirIsError", SpikeConfig(port: stub.port, name: nil, dirs: [dir.path])),
            ("e2_fileIsError", SpikeConfig(port: stub.port, files: [file.path])),
          ]
          for (index, run) in runs.enumerated() {
            var config = run.1
            config.noPactsIsError = [nil, true, false, true, true][index]
            let fixed = config
            dump(run.0, await offPool { Spike.verify(fixed) })
          }
        }
      }
    }
  }

  // S9-F: are the state and description filters regular expressions, and does an alternation select both?
  @Test func f_filters() async throws {
    try await withTemporaryDirectory { dir in
      let a = Pacts.Entry(description: "a request for user 1", states: [.init(name: "state A")], path: "/users/1")
      let b = Pacts.Entry(description: "a request for user 2", states: [.init(name: "state B")], path: "/users/2")
      let c = Pacts.Entry(description: "a request for user 3", path: "/users/3")
      let file = try Pacts.write(Pacts.pact(interactions: [a, b, c]), named: "three.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let runs: [(String, String?, String?)] = [
          ("f_stateA", nil, "state A"),
          ("f_stateAlternation", nil, "(?:state A)|(?:state B)"),
          ("f_stateSubstring", nil, "state"),
          ("f_descriptionAlternation", "(?:for user 1)|(?:for user 3)", nil),
        ]
        for (name, description, state) in runs {
          let config = SpikeConfig(port: stub.port, files: [file.path], filterDescription: description, filterState: state)
          dump(name, await offPool { Spike.verify(config) })
        }
      }
    }
  }

  // S9-F2: a pact from a URL, and the consumer filter.
  @Test func f2_urlAndConsumers() async throws {
    try await withTemporaryDirectory { dir in
      _ = try Pacts.write(Pacts.user(consumer: "ConsumerA"), named: "a.json", in: dir)
      _ = try Pacts.write(Pacts.pact(consumer: "ConsumerB", interactions: [.init(description: "b only", path: "/users/9")]),
                          named: "b.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let url = SpikeConfig(port: stub.port, urls: ["http://127.0.0.1:\(stub.port)/pacts/user.json"])
        dump("f2_url", await offPool { Spike.verify(url) })
        let consumers = SpikeConfig(port: stub.port, dirs: [dir.path], consumers: ["ConsumerA"])
        dump("f2_consumers", await offPool { Spike.verify(consumers) })
      }
    }
  }

  // S9-G: does a mock server wait for a verification in flight? The verifier is held inside a provider request.
  @Test func g_lock() async throws {
    let gate = Gate()
    let (arrived, arrival) = AsyncStream.makeStream(of: Void.self)
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer({ _ in
        arrival.yield()
        await gate.wait()
        return .json(200, #"{"id": 42, "name": "Ann"}"#)
      }) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path], timeoutMs: 30_000)
        async let result = offPool { Spike.verify(config) }
        for await _ in arrived { break }
        let seconds = await offPool { Spike.mockServerRoundTrip() }
        print("SPIKE g_lock: a mock server round trip took \(seconds) s while a verification waited")
        await gate.open()
        dump("g_lock", await result)
        #expect(seconds < 1)
      }
    }
  }

  // S9-H: four verifications at once, each on its own queue.
  @Test func h_parallel() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer(Pacts.provider()) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path])
        let codes = await withTaskGroup(of: Int32.self) { group in
          for _ in 0..<4 { group.addTask { await offPool { Spike.verify(config) }.code } }
          return await group.reduce(into: []) { $0.append($1) }
        }
        print("SPIKE h_parallel codes=\(codes)")
        #expect(codes == [0, 0, 0, 0])
      }
    }
  }

  // S9-I: what the verifier sends to a broker, with selectors and with NULL arrays.
  @Test func i_broker() async throws {
    try await withStubServer(Pacts.broker()) { stub in
      let base = "http://127.0.0.1:\(stub.port)"
      let full = SpikeBroker(url: base, token: "test-token", pending: true, wip: "2024-12-30", tags: ["test", "unit"],
                             branch: "main", selectors: [#"{"consumer":"Test-app","fallbackTag":"main","latest":true,"tag":"prod"}"#])
      dump("i_full", await offPool { Spike.verify(SpikeConfig(port: 1, broker: full)) })
      let basic = SpikeBroker(url: base, username: "test-user", password: "test-pass", nilArrays: true)
      dump("i_basicNilArrays", await offPool { Spike.verify(SpikeConfig(port: 1, broker: basic)) })
      let empty = SpikeBroker(url: base, username: "test-user", password: "test-pass")
      dump("i_basicEmptyArrays", await offPool { Spike.verify(SpikeConfig(port: 1, broker: empty)) })
      await requests("i_broker", stub)
    }
  }

  // S9-J: the request timeout.
  @Test func j_timeout() async throws {
    try await withTemporaryDirectory { dir in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: dir)
      try await withStubServer({ _ in
        try? await Task.sleep(for: .seconds(5))
        return .json(200, #"{"id": 42, "name": "Ann"}"#)
      }) { stub in
        let config = SpikeConfig(port: stub.port, files: [file.path], timeoutMs: 1000)
        dump("j_timeout", await offPool { Spike.verify(config) })
      }
    }
  }
}
