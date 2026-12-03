import Foundation
import Network
import Testing
import UsersProvider

/// The service over real HTTP: one server and one store for each test.
@Suite(.timeLimit(.minutes(1))) struct UsersServiceTests {
  private struct Reply {
    let response: HTTPURLResponse
    let data: Data

    var status: Int { response.statusCode }

    func decoded<T: Decodable>(_ type: T.Type) throws -> T {
      try JSONDecoder().decode(T.self, from: data)
    }
  }

  private struct ErrorBody: Decodable {
    let error: String
  }

  /// A user with the key of either release.
  private struct AnyRelease: Decodable {
    let id: Int
    let name: String?
    let fullName: String?
    let email: String
  }

  private func withService<T>(
    release: UsersService.Release = .v1, _ body: (HTTPServer, UsersStore) async throws -> T
  ) async throws -> T {
    let store = UsersStore()
    let service = UsersService(store: store, release: release)
    let server = try await HTTPServer.start { await service.handle($0) }
    defer { server.stop() }
    return try await body(server, store)
  }

  private func send(
    _ method: String, _ path: String, to server: HTTPServer, body: Data? = nil
  ) async throws -> Reply {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    var request = URLRequest(url: server.baseURL.appending(path: path))
    request.httpMethod = method
    let data: Data
    let response: URLResponse
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      (data, response) = try await session.upload(for: request, from: body)
    } else {
      (data, response) = try await session.data(for: request)
    }
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return Reply(response: http, data: data)
  }

  @Test func listsUsersSortedById() async throws {
    try await withService { server, store in
      // The store keeps users in a dictionary, so with enough users a missing sort shows almost every time.
      var added: [UserRecord] = []
      for name in ["Mary", "Ann", "Joe", "Sue", "Bob", "Eve", "Tom", "Liz"] {
        added.append(await store.add(name: name, email: "\(name.lowercased())@example.com"))
      }
      let reply = try await send("GET", "users", to: server)
      #expect(reply.status == 200)
      #expect(reply.response.value(forHTTPHeaderField: "Content-Type") == "application/json")
      let users = try reply.decoded([UserRecord].self)
      #expect(users == added)
      #expect(users.map(\.id) == Array(42...49))
    }
  }

  @Test func listsNoUsersAsAnEmptyArray() async throws {
    try await withService { server, _ in
      let reply = try await send("GET", "users", to: server)
      #expect(reply.status == 200)
      #expect(try reply.decoded([UserRecord].self) == [])
    }
  }

  @Test func fetchesAUser() async throws {
    try await withService { server, store in
      let mary = await store.add(name: "Mary", email: "mary@example.com")
      #expect(mary.id == 42)
      let reply = try await send("GET", "users/42", to: server)
      #expect(reply.status == 200)
      #expect(try reply.decoded(UserRecord.self) == mary)
    }
  }

  @Test func missingUserIs404() async throws {
    try await withService { server, _ in
      let reply = try await send("GET", "users/99", to: server)
      #expect(reply.status == 404)
      #expect(try reply.decoded(ErrorBody.self).error == "user 99 not found")
    }
  }

  @Test func nonIntegerIdIs400() async throws {
    try await withService { server, _ in
      let reply = try await send("GET", "users/mary", to: server)
      #expect(reply.status == 400)
      #expect(try reply.decoded(ErrorBody.self).error == "user id mary is not an integer")
    }
  }

  @Test func createsAUserWithALocation() async throws {
    try await withService { server, store in
      let reply = try await send("POST", "users", to: server, body: Data(#"{"name": "Ann"}"#.utf8))
      #expect(reply.status == 201)
      #expect(reply.response.value(forHTTPHeaderField: "Location") == "/users/42")
      let user = try reply.decoded(UserRecord.self)
      #expect(user == UserRecord(id: 42, name: "Ann", email: "ann@example.com"))
      #expect(await store.user(id: 42) == user)
    }
  }

  @Test func undecodableBodyIs400() async throws {
    try await withService { server, store in
      let reply = try await send("POST", "users", to: server, body: Data(#"{"nickname": "Ann"}"#.utf8))
      #expect(reply.status == 400)
      #expect(try reply.decoded(ErrorBody.self).error == "the body must be a JSON object with a name")
      #expect(await store.all().isEmpty)
    }
  }

  @Test func unknownRoutesAre404() async throws {
    try await withService { server, _ in
      for (method, path) in [("GET", "people"), ("DELETE", "users/42"), ("GET", "users/42/friends")] {
        let reply = try await send(method, path, to: server)
        #expect(reply.status == 404, "\(method) /\(path)")
        #expect(try reply.decoded(ErrorBody.self).error == "no route", "\(method) /\(path)")
      }
    }
  }

  @Test func secondReleaseRenamesNameToFullName() async throws {
    try await withService(release: .v2) { server, store in
      _ = await store.add(name: "Mary", email: "mary@example.com")
      let reply = try await send("GET", "users/42", to: server)
      #expect(reply.status == 200)
      let user = try reply.decoded(AnyRelease.self)
      #expect(user.fullName == "Mary")
      #expect(user.name == nil)
      #expect(user.email == "mary@example.com")

      let created = try await send("POST", "users", to: server, body: Data(#"{"name": "Ann"}"#.utf8))
      #expect(created.status == 201)
      #expect(try created.decoded(AnyRelease.self).fullName == "Ann")
    }
  }

  @Test func resetStartsTheIdsAgainAt42() async throws {
    let store = UsersStore()
    _ = await store.add(name: "Mary", email: "mary@example.com")
    _ = await store.add(name: "Ann", email: "ann@example.com")
    await store.reset()
    #expect(await store.all().isEmpty)
    #expect(await store.add(name: "Joe", email: "joe@example.com").id == 42)
  }

  @Test func requestOverOneMebibyteIs413() async throws {
    try await withService { server, store in
      let body = Data(repeating: UInt8(ascii: "a"), count: HTTPServer.maximumRequestSize + 1)
      let reply = try await send("POST", "users", to: server, body: body)
      #expect(reply.status == 413)
      #expect(await store.all().isEmpty)
    }
  }

  @Test func malformedRequestLineIs400() async throws {
    try await withService { server, _ in
      let reply = try await exchange(Data("NOT A REQUEST LINE AT ALL\r\n\r\n".utf8), with: server)
      #expect(reply.hasPrefix("HTTP/1.1 400 Bad Request\r\n"))
    }
  }

  @Test func headOverOneMebibyteIs413() async throws {
    try await withService { server, store in
      var head = Data("GET /users HTTP/1.1\r\nX-Padding: ".utf8)
      head.append(Data(repeating: UInt8(ascii: "a"), count: HTTPServer.maximumRequestSize))
      let reply = try await exchange(head, with: server)
      #expect(reply.hasPrefix("HTTP/1.1 413 Content Too Large\r\n"))
      #expect(await store.all().isEmpty)
    }
  }

  /// Sends raw bytes, finishes sending, and returns everything the server answers before it closes.
  private func exchange(_ bytes: Data, with server: HTTPServer) async throws -> String {
    let port = try #require(NWEndpoint.Port(rawValue: server.port))
    let connection = NWConnection(host: "127.0.0.1", port: port, using: .tcp)
    defer { connection.cancel() }
    let (chunks, continuation) = AsyncThrowingStream.makeStream(of: Data.self)
    // No state handler: once both sides have closed, the connection goes to `failed` (Network is down), sometimes
    // before the reply is read. A connection that really fails also fails the pending receive.
    @Sendable func read() {
      connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
        if let data { continuation.yield(data) }
        if let error {
          continuation.finish(throwing: error)
        } else if isComplete {
          continuation.finish()
        } else {
          read()
        }
      }
    }
    connection.start(queue: DispatchQueue(label: "users-provider-tests.raw-client"))
    connection.send(
      content: bytes, contentContext: .finalMessage, isComplete: true,
      completion: .contentProcessed { error in
        if let error { continuation.finish(throwing: error) }
      })
    read()
    var reply = Data()
    for try await chunk in chunks { reply.append(chunk) }
    return String(decoding: reply, as: UTF8.self)
  }
}
