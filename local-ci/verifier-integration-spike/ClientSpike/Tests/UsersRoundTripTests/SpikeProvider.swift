import Foundation

// Spike S2/S3: an app-shaped users provider with a state handler, per release, and a request log.

enum SpikeRelease: String, Sendable, CaseIterable { case v1, v2, status500 }
enum StateReply: String, Sendable { case id, empty }

struct V1User: Encodable { let id: Int; let name: String; let email: String }
struct V2User: Encodable { let id: Int; let fullName: String; let email: String }
struct ErrorBody: Encodable { let error: String }
struct IDBody: Encodable { let id: Int }
struct EmptyBody: Encodable {}
struct StateChangeHead: Decodable { let state: String }
struct StateChangeParams: Decodable { let params: [String: String]? }
struct NewUser: Decodable { let name: String }

actor SpikeStore {
  private var users: [Int: (name: String, email: String)] = [:]
  private var nextID = 42
  func reset() { users = [:]; nextID = 42 }
  func add(name: String) -> Int {
    let id = nextID
    nextID += 1
    users[id] = (name, "\(name.lowercased())@example.com")
    return id
  }
  func user(_ id: Int) -> (name: String, email: String)? { users[id] }
  func all() -> [(id: Int, name: String, email: String)] {
    users.keys.sorted().map { (id: $0, name: users[$0]!.name, email: users[$0]!.email) }
  }
}

actor SpikeLog {
  private(set) var lines: [String] = []
  private(set) var stateBodies: [String] = []
  private(set) var stateReplies: [String] = []
  func request(_ request: SpikeRequest) {
    lines.append("\(request.method) \(request.target)")
    if request.path == "/_pact/provider-states" { stateBodies.append(request.text) }
  }
  func reply(_ text: String) { stateReplies.append(text) }
}

struct SpikeProvider: Sendable {
  let release: SpikeRelease
  let stateReply: StateReply
  let store = SpikeStore()
  let log = SpikeLog()

  func user(_ id: Int, _ name: String, _ email: String) -> SpikeResponse {
    switch release {
    case .v2: .json(200, V2User(id: id, fullName: name, email: email))
    case .v1, .status500: .json(200, V1User(id: id, name: name, email: email))
    }
  }

  func handle(_ request: SpikeRequest) async -> SpikeResponse {
    await log.request(request)
    let parts = request.path.split(separator: "/").map(String.init)
    switch (request.method, parts) {
    case ("POST", ["_pact", "provider-states"]):
      let state = (try? JSONDecoder().decode(StateChangeHead.self, from: request.body))?.state ?? ""
      let params = (try? JSONDecoder().decode(StateChangeParams.self, from: request.body))?.params
      await store.reset()
      var response = SpikeResponse.json(200, EmptyBody())
      switch state {
      case "a user exists":
        let id = await store.add(name: params?["name"] ?? "Mary")
        if stateReply == .id { response = .json(200, IDBody(id: id)) }
      case "two users exist":
        _ = await store.add(name: "Mary")
        _ = await store.add(name: "Ann")
      case "no users exist":
        break
      default:
        response = .json(400, ErrorBody(error: "unknown state \(state)"))
      }
      await log.reply("\(response.status) \(String(decoding: response.body, as: UTF8.self))")
      return response
    case ("GET", ["users"]):
      let users = await store.all()
      switch release {
      case .v2: return .json(200, users.map { V2User(id: $0.id, fullName: $0.name, email: $0.email) })
      case .v1, .status500: return .json(200, users.map { V1User(id: $0.id, name: $0.name, email: $0.email) })
      }
    case ("GET", let p) where p.count == 2 && p[0] == "users":
      guard let id = Int(p[1]) else { return .json(400, ErrorBody(error: "bad id \(p[1])")) }
      if release == .status500 { return .json(500, ErrorBody(error: "internal error")) }
      guard let found = await store.user(id) else { return .json(404, ErrorBody(error: "user \(id) not found")) }
      return user(id, found.name, found.email)
    case ("POST", ["users"]):
      guard let new = try? JSONDecoder().decode(NewUser.self, from: request.body) else {
        return .json(400, ErrorBody(error: "bad body"))
      }
      let id = await store.add(name: new.name)
      var response = user(id, new.name, "\(new.name.lowercased())@example.com")
      response.status = 201
      response.headers["Location"] = "/users/\(id)"
      return response
    default:
      return .json(404, ErrorBody(error: "no route"))
    }
  }
}
