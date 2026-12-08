import Foundation
import PactSwiftVerifier
import Testing

private typealias Options = ProviderVerifier.Options

private let pluginPact = #"""
  {"consumer":{"name":"PluginConsumer"},"provider":{"name":"PluginProvider"},"interactions":[],
   "metadata":{"pactSpecification":{"version":"4.0"},"plugins":[{"name":"protobuf","version":"0.3.15","configuration":{}}]}}
  """#
private let expectedReason =
  "the pact between PluginConsumer and PluginProvider needs the Pact plugin protobuf 0.3.15, "
  + "which the Pact core would download and run if it is not installed; pass Options(allowPlugins: true) to verify it"

/// A pact with the given consumer, provider and metadata parts, as JSON text. A nil provider leaves the key out.
private func pact(
  consumer: String = #"{"name":"PluginConsumer"}"#, provider: String? = #"{"name":"PluginProvider"}"#,
  plugins: String = #"[{"name":"protobuf","version":"0.3.15","configuration":{}}]"#
) -> String {
  let providerPart = provider.map { #""provider":\#($0),"# } ?? ""
  return
    #"{"consumer":\#(consumer),\#(providerPart)"interactions":[],"metadata":{"pactSpecification":{"version":"4.0"},"plugins":\#(plugins)}}"#
}

private func write(_ text: String, named name: String, in directory: URL) throws -> URL {
  let file = directory.appending(path: name)
  try Data(text.utf8).write(to: file)
  return file
}

private func options(_ source: Options.PactsSource, provider: String = "PluginProvider", allowPlugins: Bool = false) -> Options {
  Options(provider: .init(name: provider, port: 8080), pactsSource: source, allowPlugins: allowPlugins)
}

/// The reason of the `invalidOptions` that the plugin check throws, or nil when it does not throw.
private func refusal(_ options: Options) -> String? {
  do throws(ProviderVerifier.VerificationError) {
    try options.refusePluginPacts()
    return nil
  } catch {
    guard case .invalidOptions(let invalid) = error else { return nil }
    return invalid.reason
  }
}

@Suite("Plugin pacts", .timeLimit(.minutes(1)))
struct PluginPactTests {
  @Test
  func aPluginPactFileIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      let file = try write(pluginPact, named: "pact.json", in: directory)
      let reason = refusal(options(.files([file])))
      #expect(reason == expectedReason)
      #expect(reason?.contains(directory.path) == false)
    }
  }

  @Test
  func aPluginPactInADirectoryIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      _ = try write(pluginPact, named: "pact.json", in: directory)
      #expect(refusal(options(.directories([directory]))) == expectedReason)
    }
  }

  @Test
  func aPluginPactWithAnyFileNameIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      _ = try write(pluginPact, named: ".hidden-pact", in: directory)
      #expect(refusal(options(.directories([directory]))) == expectedReason)
    }
  }

  @Test
  func aPluginPactInASubdirectoryIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      let sub = directory.appending(path: "nested", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
      _ = try write(pluginPact, named: "pact.json", in: sub)
      #expect(refusal(options(.directories([directory]))) == expectedReason)
    }
  }

  @Test
  func aPluginPactInASymlinkedDirectoryIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      let real = directory.appending(path: "real", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
      _ = try write(pluginPact, named: "pact.json", in: real)
      let link = directory.appending(path: "link", directoryHint: .isDirectory)
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
      #expect(refusal(options(.directories([link]))) == expectedReason)
    }
  }

  @Test
  func aSymlinkToAPluginPactIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      let outside = directory.appending(path: "outside", directoryHint: .isDirectory)
      let pacts = directory.appending(path: "pacts", directoryHint: .isDirectory)
      for folder in [outside, pacts] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
      let target = try write(pluginPact, named: "pact.json", in: outside)
      try FileManager.default.createSymbolicLink(at: pacts.appending(path: "link.json"), withDestinationURL: target)
      #expect(refusal(options(.directories([pacts]))) == expectedReason)
    }
  }

  @Test
  func aPluginPactForAnotherProviderIsIgnored() async throws {
    try await withTemporaryDirectory { directory in
      _ = try write(pluginPact, named: "pact.json", in: directory)
      #expect(refusal(options(.directories([directory]), provider: "Other")) == nil)
    }
  }

  @Test
  func aPluginPactWithoutAProviderNameIsNamedProvider() async throws {
    try await withTemporaryDirectory { directory in
      _ = try write(pact(provider: nil), named: "pact.json", in: directory)
      let reason = refusal(options(.directories([directory]), provider: "provider"))
      #expect(reason?.hasPrefix("the pact between PluginConsumer and provider needs") == true, "\(String(describing: reason))")
      #expect(refusal(options(.directories([directory]), provider: "Other")) == nil)
    }
  }

  @Test
  func aPluginPactWithANonStringProviderNameIsRefused() async throws {
    try await withTemporaryDirectory { directory in
      _ = try write(pact(provider: #"{"name":42}"#), named: "pact.json", in: directory)
      let reason = refusal(options(.directories([directory]), provider: "Other"))
      #expect(reason?.contains("and an unnamed provider needs") == true, "\(String(describing: reason))")
    }
  }

  @Test
  func aMalformedPluginEntryIsStillRefused() async throws {
    try await withTemporaryDirectory { directory in
      let file = try write(pact(plugins: "[42]"), named: "pact.json", in: directory)
      let reason = refusal(options(.files([file])))
      #expect(reason?.contains("needs the Pact plugin (unnamed), ") == true, "\(String(describing: reason))")
    }
  }

  @Test
  func twoPluginsAreNamed() async throws {
    try await withTemporaryDirectory { directory in
      let plugins = #"[{"name":"protobuf","version":"0.3.15"},{"name":"csv","version":"0.0.6"}]"#
      let file = try write(pact(plugins: plugins), named: "pact.json", in: directory)
      let reason = refusal(options(.files([file])))
      #expect(reason?.contains("needs the Pact plugins protobuf 0.3.15, csv 0.0.6, ") == true, "\(String(describing: reason))")
    }
  }

  @Test
  func longNamesAreCut() async throws {
    try await withTemporaryDirectory { directory in
      let long = String(repeating: "x", count: 300)
      let file = try write(pact(consumer: #"{"name":"\#(long)"}"#), named: "pact.json", in: directory)
      let reason = refusal(options(.files([file])))
      let cut = String(repeating: "x", count: 100) + "…"
      #expect(reason?.hasPrefix("the pact between \(cut) and PluginProvider needs") == true, "\(String(describing: reason))")
    }
  }

  @Test
  func aFileThatIsNotJSONIsLeftToTheCore() async throws {
    try await withTemporaryDirectory { directory in
      let file = try write("not json", named: "pact.json", in: directory)
      #expect(refusal(options(.files([file]))) == nil)
    }
  }

  @Test
  func aMissingFileIsLeftToTheCore() async throws {
    try await withTemporaryDirectory { directory in
      #expect(refusal(options(.files([directory.appending(path: "missing.json")]))) == nil)
    }
  }

  @Test
  func anEmptyPluginListIsAccepted() async throws {
    try await withTemporaryDirectory { directory in
      let file = try write(pact(plugins: "[]"), named: "pact.json", in: directory)
      #expect(refusal(options(.files([file]))) == nil)
    }
  }

  @Test
  func allowPluginsSkipsTheCheck() async throws {
    try await withTemporaryDirectory { directory in
      let file = try write(pluginPact, named: "pact.json", in: directory)
      // Only the check runs here: `verify` with this option would make the core download the plugin.
      #expect(refusal(options(.files([file]), allowPlugins: true)) == nil)
    }
  }

  @Test
  func brokerAndURLSourcesAreNotChecked() throws {
    let url = try #require(URL(string: "http://127.0.0.1:9/p.json"))
    #expect(refusal(options(.urls([url]))) == nil)
    let broker = PactBroker(url: try #require(URL(string: "https://broker.example.com")), auth: .token(.init("t")), providerName: "PluginProvider")
    #expect(refusal(options(.broker(broker))) == nil)
  }

  @Test
  func verifyRefusesBeforeTheCoreRuns() async throws {
    try await withTemporaryDirectory { directory in
      // A plugin that cannot exist: if the check ever stops throwing, the core finds nothing to download or run.
      let file = try write(
        pluginPact.replacingOccurrences(of: "protobuf", with: "pactswift-test-no-such-plugin"),
        named: "pact.json", in: directory)
      do {
        _ = try await ProviderVerifier().verify(options: options(.files([file])))
        Issue.record("verify should have thrown")
      } catch let error as ProviderVerifier.VerificationError {
        guard case .invalidOptions(let failure) = error else {
          Issue.record("unexpected error \(error)")
          return
        }
        let reason = failure.reason
        #expect(reason == expectedReason.replacingOccurrences(of: "protobuf", with: "pactswift-test-no-such-plugin"))
      } catch {
        Issue.record("unexpected error \(error)")
      }
    }
  }
}
