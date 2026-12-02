import Foundation
import PactSwift

struct BodyError: Error, CustomStringConvertible { var description: String { "BodyError from the test body" } }
struct User: Decodable { let name: String }

func pact(_ name: String) -> Pact {
  Pact(consumer: "s3-\(name)", provider: "s3-provider", writer: PactFileWriter(mode: .resetOnFirstWrite),
       directory: FileManager.default.temporaryDirectory.appending(path: "s3-pacts"))
}

let ok = Interaction("get ok").withRequest(method: .get, path: "/ok").willRespondWith(status: 200)
let user = Interaction("get user").withRequest(method: .get, path: "/user")
  .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: ["name": "x"])

func get(_ server: MockServer, _ path: String) async throws -> (Int, Data) {
  let (data, response) = try await URLSession.shared.data(from: server.baseURL.appending(path: path))
  return ((response as! HTTPURLResponse).statusCode, data)
}

/// Requests /wrong (the mock server answers 500 with a mismatch), then decodes → DecodingError.
func mismatchThenDecode(_ server: MockServer) async throws {
  let (status, data) = try await get(server, "/wrong")
  print("S3 mismatched request answered \(status): \(String(decoding: data, as: UTF8.self).prefix(120))")
  _ = try JSONDecoder().decode(User.self, from: data)
}

func shape() -> String { ProcessInfo.processInfo.environment["PACTSWIFT_SPIKE_SHAPE"] ?? "b" }
