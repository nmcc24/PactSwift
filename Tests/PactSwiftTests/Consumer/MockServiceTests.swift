import Foundation
import PactSwift
import Testing

private let consumerName = "pactswift-unit-tests"
private let providerName = "unit-test-api-provider"

private func mockPact(_ directory: URL, transport: Transport = .http) -> Pact {
  makePact(directory, consumer: consumerName, provider: providerName, mode: .merge, transport: transport)
}

/// `date` cut to the start of its minute.
private func minute(_ date: Date) -> Date {
  Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
}

private func fileWasWritten(in directory: URL) -> Bool {
  pactFileExists(in: directory, consumer: consumerName, provider: providerName)
}

private let jsonHeader = ["Content-Type": "application/json"]

/// The mismatches of a failed verification, or nil after recording an issue.
private func verificationMismatches(_ error: PactError?) -> [Mismatch]? {
  guard case .verificationFailed(let mismatches, nil)? = error else {
    Issue.record("unexpected result \(String(describing: error))")
    return nil
  }
  return mismatches
}

@Suite("MockService", .timeLimit(.minutes(2))) struct MockServiceTests {
  @Test("testMockService_SimpleGetRequest") func simpleGetRequest() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for a list")
        .given("elements exist")
        .withRequest(method: .get, path: "/elements")
        .willRespondWith(status: 200)
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/elements")
      }
      #expect(reply.status == 200)
      #expect(fileWasWritten(in: directory))
    }
  }

  @Test("testMockService_SuccessfulGETRequest") func successfulGETRequest() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of users")
        .given("users exist")
        .withRequest(method: .get, path: "/user")
        .willRespondWith(status: 200, body: ["foo": "bar"])
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/user")
      }
      #expect(try reply.json()["foo"]?.string == "bar")
    }
  }

  @Test("testMockService_SuccessfulGETRequest_OverSSL") func successfulGETRequestOverHTTPS() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of users over SSL connection")
        .given("users exist")
        .withRequest(method: .get, path: "/user")
        .willRespondWith(status: 200, body: ["foo": "bar"])
      let reply = try await mockPact(directory, transport: .https).run(interaction) { server in
        #expect(server.baseURL.scheme == "https")
        return try await call(server, "/user")
      }
      #expect(try reply.json()["foo"]?.string == "bar")
    }
  }

  @Test("testMockService_Fails_WhenRequestMissing") func failsWhenRequestMissing() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for alligators")
        .given("alligators exist")
        .withRequest(method: .get, path: "/actors")
        .willRespondWith(status: 200)
      let error = await thrownPactError {
        try await mockPact(directory).run(interaction) { _ in }
      }
      guard let mismatches = verificationMismatches(error) else { return }
      #expect(mismatches.count == 1)
      #expect(mismatches.first?.kind == .missingRequest)
      #expect(mismatches.first?.method == "GET")
      #expect(mismatches.first?.path == "/actors")
      #expect(!fileWasWritten(in: directory))
    }
  }

  @Test("testMockService_Fails_WhenRequestPathInvalid") func failsWhenRequestPathInvalid() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for alligators")
        .given("alligators exist")
        .withRequest(method: .get, path: "/user")
        .willRespondWith(status: 200, body: ["foo": "bar"])
      let error = await thrownPactError {
        try await mockPact(directory).run(interaction) { server in
          _ = try await call(server, "/invalidPath")
        }
      }
      guard let mismatches = verificationMismatches(error) else { return }
      #expect(mismatches.contains { $0.kind == .missingRequest && $0.path == "/user" })
      #expect(mismatches.contains { $0.kind == .requestNotFound && $0.path == "/invalidPath" })
      let text = error?.description ?? ""
      #expect(text.contains("GET /user"))
      #expect(text.contains("GET /invalidPath"))
      #expect(!fileWasWritten(in: directory))
    }
  }

  @Test("testMockService_Fails_WhenUnexpectedQuery") func failsWhenUnexpectedQuery() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of users")
        .given("users exist")
        .withRequest(method: .get, path: "/user", query: ["state": [.equalTo("NSW")], "page": ["2"]])
        .willRespondWith(status: 200)
      let error = await thrownPactError {
        try await mockPact(directory).run(interaction) { server in
          _ = try await call(server, "/user?state=VIC")
        }
      }
      guard let mismatches = verificationMismatches(error) else { return }
      let details = mismatches.filter { $0.kind == .requestMismatch }.flatMap(\.details)
      #expect(details.contains { $0.type == "QueryMismatch" && $0.parameter == "state" })
      #expect(details.contains { $0.type == "QueryMismatch" && $0.parameter == "page" })
      #expect(!fileWasWritten(in: directory))
    }
  }

  /// The interaction of rows 7 to 9: a POST of `{"foo": "bar"}` to `/user`.
  private static let createUser = Interaction("Request for list of users")
    .given("users exist")
    .withRequest(method: .post, path: "/user", body: ["foo": "bar"])
    .willRespondWith(status: 201)

  /// Runs `createUser` with a body that sends one request, and returns the details of the mismatches.
  private func failingCreateUser(
    send: @escaping @Sendable (MockServer) async throws -> HTTPReply
  ) async throws -> [Mismatch.Detail] {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await mockPact(directory).run(Self.createUser) { server in
          _ = try await send(server)
        }
      }
      #expect(!fileWasWritten(in: directory))
      guard let mismatches = verificationMismatches(error) else { return [] }
      return mismatches.filter { $0.kind == .requestMismatch }.flatMap(\.details)
    }
  }

  @Test("testMockService_Fails_WhenBodyMismatch") func failsWhenBodyMismatch() async throws {
    // 1.x sent no Content-Type. URLSession then sets application/x-www-form-urlencoded, and the core reports
    // BodyTypeMismatch instead of comparing the bodies.
    let details = try await failingCreateUser { server in
      try await call(server, "/user", method: "POST", headers: jsonHeader, body: #"{"foo":"baz"}"#)
    }
    #expect(details.contains { $0.type == "BodyMismatch" && $0.path == "$.foo" }, "\(details)")
  }

  @Test("testMockService_Fails_WhenBodyIsEmptyObject") func failsWhenBodyIsEmptyObject() async throws {
    let details = try await failingCreateUser { server in
      try await call(server, "/user", method: "POST", headers: jsonHeader, body: "{\n\n}")
    }
    // The core reports the missing keys of the root object at "$".
    #expect(details.contains { $0.type == "BodyMismatch" && $0.path == "$" }, "\(details)")
  }

  @Test("testMockService_Fails_WhenRequestBodyMissing") func failsWhenRequestBodyMissing() async throws {
    let details = try await failingCreateUser { server in
      try await call(server, "/user", method: "POST")
    }
    // The core reports a missing body at the path "/", not "$".
    #expect(details.contains { $0.type == "BodyMismatch" && $0.path == "/" }, "\(details)")
  }

  @Test("testMockService_Fails_WithHeaderMismatch") func failsWithHeaderMismatch() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of users")
        .given("users exist")
        .withRequest(method: .get, path: "/user", headers: ["testKey": "test/value"])
        .willRespondWith(status: 200)
      let error = await thrownPactError {
        try await mockPact(directory).run(interaction) { server in
          _ = try await call(server, "/user")
        }
      }
      guard let mismatches = verificationMismatches(error) else { return }
      let details = mismatches.filter { $0.kind == .requestMismatch }.flatMap(\.details)
      #expect(details.contains { $0.type == "HeaderMismatch" && $0.key == "testKey" })
      #expect(!fileWasWritten(in: directory))
    }
  }

  // MARK: - Using matchers

  @Test("testMockService_Succeeds_ForGetWithMatcherInRequestPath") func matcherInRequestPath() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for a list of foo")
        .given("foos exist")
        .withRequest(
          method: .get,
          path: .regex(#"^/\w+/([a-z])+/world$"#, example: "/hello/dear/world")
        )
        .willRespondWith(status: 200)
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/hello/cruel/world")
      }
      #expect(reply.status == 200)
    }
  }

  @Test("testMockService_Succeeds_ForPOSTRequestWithMatchersInRequestBody")
  func matchersInPOSTBodyAndDateTimeExpression() async throws {
    let format = "yyyy-MM-dd HH:mm"
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request to create a new user")
        .given("user does not exist")
        .withRequest(
          method: .post,
          path: "/user/add",
          headers: ["Content-Type": "application/json"],
          body: ["name": .like("Joe"), "age": .integerLike(42)]
        )
        .willRespondWith(
          status: 201,
          body: ["start": .dateTimeExpression("@ next hour", format: format)]
        )
      let before = Date()
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/user/add", method: "POST", headers: jsonHeader, body: #"{"name":"Joseph","age":24}"#)
      }
      let after = Date()
      #expect(reply.status == 201)
      let start = try reply.json()["start"]?.string ?? ""
      #expect(matches(start, regex: #"\d{4}-\d{2}-\d{2} \d{2}:\d{2}"#))
      // The core takes Local::now() as the base. 1.x compared the text at minute precision, which fails at a
      // minute boundary, so this is a window.
      let date = exampleFormatter(format, timeZone: .current).date(from: start)
      if let date {
        // The core reads its clock while serving the request inside `run`, so between `before` and `after`. The format
        // has no seconds, so the text is the clock plus one hour cut to the minute. That makes the window exact: the
        // minute of `before` + 1 h up to the minute of `after` + 1 h, with no slack. A date a minute or more off in
        // either direction fails. A shift of a few seconds shows only when it crosses a minute boundary, because
        // the text carries no seconds.
        let earliest = minute(before.addingTimeInterval(3600))
        let latest = minute(after.addingTimeInterval(3600))
        #expect(date >= earliest && date <= latest, "start \(start) is outside \(earliest) to \(latest)")
      } else {
        Issue.record("the date \(start) does not follow the format \(format)")
      }
    }
  }

  @Test("testMockService_Succeeds_WithMatchersInRequestBody") func matchersInRequestBody() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request to update a user")
        .given("user exists")
        .withRequest(
          method: .put,
          path: "/user/update",
          headers: ["Content-Type": .equalTo("application/json")],
          body: ["name": .like("Joe"), "age": .like(42)]
        )
        .willRespondWith(status: 201)
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/user/update", method: "PUT", headers: jsonHeader, body: #"{"name":"Joe","age":42}"#)
      }
      #expect(reply.status == 201)
    }
  }

  @Test("testMockService_Succeeds_WithMatchersInEachLike") func matchersInEachLike() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request to get a user with options")
        .given("user with options exists")
        .withRequest(method: .get, path: "/user/options")
        .willRespondWith(status: 200, body: ["options": .eachLike(.like("option_one"), min: 3)])
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/user/options")
      }
      let options = try reply.json()["options"]?.items ?? []
      #expect(options.count == 3)
      #expect(options.allSatisfy { $0.string == "option_one" })
    }
  }

  @Test("testMockService_Succeeds_WithMatchers") func responseMatchers() async throws {
    let responseBody: PactValue = [
      "foo": .like("bar"),
      "baz": .eachLike(123, min: 1, max: 5),
      "nullable_key": .matchNull(),
      "one_of_string": .oneOf(["white", "gray", "blue", "yellow", "green", "black"]),
      "one_of_int": .oneOf([3, 1, 2, 4]),
    ]
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of users")
        .given("users exist")
        .withRequest(method: .get, path: "/user")
        .willRespondWith(status: 200, body: responseBody)
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/user")
      }
      let json = try reply.json()
      #expect(json["foo"]?.string == "bar")
      #expect(json["baz"]?.items?.first?.number == 123)
      #expect(json["nullable_key"] == .null)
      #expect(json["one_of_string"]?.string == "white")
      #expect(json["one_of_int"]?.number == 3)
    }
  }

  @Test("testMockService_Succeeds_WithMatcherInHeaders") func matcherInHeaders() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of movies")
        .withRequest(
          method: .get,
          path: "/movies",
          headers: ["Authorization": .regex(#"^Bearer \w+$"#, example: "Bearer abcd12345")]
        )
        .willRespondWith(status: 200, body: ["foo": "bar", "baz": .eachLike(1)])
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/movies", headers: ["Authorization": "Bearer bdjksl1234352"])
      }
      #expect(reply.status == 200)
      #expect(try reply.json()["foo"]?.string == "bar")
    }
  }

  @Test("testMockService_Succeeds_WithMatchersInRequestQuery") func matchersInRequestQuery() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of songs")
        .withRequest(
          method: .get,
          path: "/songs",
          query: ["page": [.like("5")], "size": [.like("25")]]
        )
        .willRespondWith(
          status: 200,
          body: [
            "foo": "bar",
            "array_example": [.eachLike("one", min: 2, max: 10, count: 5), .eachLike(1, min: 1, max: 25)],
          ]
        )
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/songs?page=&size=25", headers: ["Authorization": "Bearer bdjksl1234352"])
      }
      #expect(reply.status == 200)
      let json = try reply.json()
      #expect(json["foo"]?.string == "bar")
      #expect(json["array_example"]?.items?.first?.items?.count == 5)
    }
  }

  @Test("testMockService_Succeeds_WithMatcherFromProviderState") func matcherFromProviderState() async throws {
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("a request")
        .given(ProviderState("a provider state with injectable values", params: ["valueA": "A", "valueB": "100"]))
        .withRequest(
          method: .post,
          path: "/values",
          headers: ["Content-Type": "application/json"],
          body: ["name": .like("George")]
        )
        .willRespondWith(
          status: 201,
          body: ["identifier": .fromProviderState("userId", example: 100), "name": .like("Mary")]
        )
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/values", method: "POST", headers: jsonHeader, body: #"{"name":"John"}"#)
      }
      #expect(reply.status == 201)

      let file = try readPact(in: directory, consumer: consumerName, provider: providerName)
      let written = file.interaction("a request")
      let params = written?["providerStates"]?.items?.first?["params"]
      #expect(params?.keys == ["valueA", "valueB"])
      #expect(params?["valueA"]?.string == "A")
      #expect(params?["valueB"]?.string == "100")
      let generator = written?.bodyGenerator("response", at: "$.identifier")
      #expect(generator?["type"]?.string == "ProviderState")
      #expect(generator?["expression"]?.string == "userId")
    }
  }

  @Test("testMockService_Succeeds_WithGenerators") func generators() async throws {
    let responseBody: PactValue = [
      "randomBool": .randomBool(),
      "randomUUID": .randomUUID(),
      "randomInt": .randomInt(min: -42, max: 4242),
      "randomDecimal": .randomDecimal(digits: 4),
      "randomHex": .randomHexadecimal(digits: 14),
      "randomString": .randomString(size: 38),
      "randomRegex": .randomString(regex: #"\d{3}/\d{4,8}"#),
      "randomDate": .randomDate(format: "yyyy/MM"),
      "randomTime": .randomTime(format: "HH:mm - ss"),
      "randomDateTime": .randomDateTime(format: "HH:mm - dd.MM.yy"),
      "specificDateTime": .dateTime(format: "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", example: Date()),
    ]
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of pets")
        .given("animals exist")
        .withRequest(method: .get, path: "/pet")
        .willRespondWith(status: 200, body: responseBody)
      let reply = try await mockPact(directory).run(interaction) { server in
        try await call(server, "/pet")
      }
      let json = try reply.json()
      #expect(json["randomBool"]?.bool != nil)
      #expect(UUID(uuidString: json["randomUUID"]?.string ?? "") != nil)
      let int = json["randomInt"]?.number ?? .nan
      #expect((-42.0...4242.0).contains(int))
      #expect(int == int.rounded())
      #expect(json["randomDecimal"]?.number != nil)
      #expect(json["randomHex"]?.string?.count == 14)
      #expect(json["randomString"]?.string?.count == 38)
      // The core regenerates `specificDateTime` as now, so it is also compared with the clock below.
      let shapes = [
        ("randomRegex", #"\d{3}/\d{4,8}"#),
        ("randomDate", #"\d{4}/\d{2}"#),
        ("randomTime", #"\d{2}:\d{2} - \d{2}"#),
        ("randomDateTime", #"\d{2}:\d{2} - \d{2}\.\d{2}\.\d{2}"#),
        ("specificDateTime", #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z"#),
      ]
      for (key, regex) in shapes {
        let value = json[key]?.string ?? ""
        #expect(matches(value, regex: regex), "\(key) is \(value)")
      }
      let specific = json["specificDateTime"]?.string ?? ""
      // The core formats Local::now() with a literal Z, so it is parsed in the local zone.
      let specificFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
      if let date = exampleFormatter(specificFormat, timeZone: .current).date(from: specific) {
        #expect((-120.0...1.0).contains(date.timeIntervalSinceNow), "specificDateTime is \(specific)")
      } else {
        Issue.record("specificDateTime \(specific) does not follow the format \(specificFormat)")
      }
    }
  }

  @Test("testMockService_Writes_PactContract") func writesThePactContract() async throws {
    let consumer = "pactswift_unit_tests_write_file"
    let provider = "with_api_provider"
    let responseBody: PactValue = [
      "foo": .like("bar"),
      "baz": .eachLike(123, min: 1, max: 5, count: 3),
      "array": .eachLike([
        .like("array_value"),
        .regex(#"\d{4}-\d{2}-\d{2}"#, example: "2021-05-15"),
        .randomUUID(),
        .eachLike(["3rd_level_nested": .eachLike(.integerLike(369))]),
      ]),
      "regex_array": .eachLike([
        "regex_key": .eachLike(.regex(#"\d{4}"#, example: "1234"), min: 2),
        "regex_nested_object": .eachLike(["regex_nested_key": .regex(#"\d{8}"#, example: "12345678")]),
      ]),
    ]
    try await withTemporaryDirectory { directory in
      let interaction = Interaction("Request for list of users")
        .given("users exist")
        .withRequest(method: .get, path: "/user")
        .willRespondWith(status: 200, body: responseBody)
      let reply = try await makePact(directory, consumer: consumer, provider: provider, mode: .merge)
        .run(interaction) { server in
          try await call(server, "/user")
        }
      let json = try reply.json()
      #expect(json["foo"]?.string == "bar")
      #expect(json["baz"]?.items?.compactMap(\.number) == [123, 123, 123])
      let regexKey = json["regex_array"]?.items?.first?["regex_key"]?.items
      #expect(regexKey?.count == 2)
      #expect(regexKey?.first?.string == "1234")

      #expect(pactFileExists(in: directory, consumer: consumer, provider: provider))
      let file = try readPact(in: directory, consumer: consumer, provider: provider)
      #expect(file["interactions"]?.items?.count == 1)
    }
  }
}
