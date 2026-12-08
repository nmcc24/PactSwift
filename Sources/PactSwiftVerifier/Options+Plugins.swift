import Foundation

extension ProviderVerifier.Options {
  /// Throws `invalidOptions` when a pact that the core would load from a `.files` or `.directories` source declares a
  /// Pact plugin and `allowPlugins` is false. A directory is read as the core reads it (pact_verifier 1.6.1,
  /// `walkdir`): every file in it, whatever its name, whose provider is the provider's name, after following a
  /// symlink to the directory or to a file. Real subdirectories are read too, which the core of 0.5.14 does but whose
  /// pacts it drops; subdirectories reached through a symlink are not. A file that cannot be read or is not JSON is
  /// left to the core, which loads no plugin from it. No message names a path.
  package func refusePluginPacts() throws(ProviderVerifier.VerificationError) {
    guard !allowPlugins else { return }
    switch pactsSource {
    case .files(let files):
      for file in files { try refusePlugin(at: file.resolvingSymlinksInPath(), providerName: nil) }
    case .directories(let directories):
      for directory in directories {
        // The core's `read_dir` follows a symlinked directory; the enumerator would not.
        let root = directory.resolvingSymlinksInPath()
        // The enumerator includes hidden files and does not descend into symlinked subdirectories.
        guard let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        else { continue }
        for case let entry as URL in entries {
          // Follows a symlink to a file, as the core's `read_pact` does.
          let target = entry.resolvingSymlinksInPath()
          guard (try? target.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
          try refusePlugin(at: target, providerName: provider.name)
        }
      }
    default:
      // `.broker` and `.urls`: the core fetches the pacts during the run.
      return
    }
  }

  private func refusePlugin(at url: URL, providerName: String?) throws(ProviderVerifier.VerificationError) {
    guard let data = FileManager.default.contents(atPath: url.path(percentEncoded: false)),
      let pact = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return }
    // As pact_models 1.3.18 `Provider::from_json` names it: "provider" when there is no name. A name that is not a
    // string becomes its JSON text there, which this does not rebuild, so it counts as a match.
    let rawName = (pact["provider"] as? [String: Any])?["name"]
    let pactProvider: String? = rawName == nil ? "provider" : rawName as? String
    if let providerName, let pactProvider, pactProvider != providerName { return }
    guard let plugins = (pact["metadata"] as? [String: Any])?["plugins"] as? [Any], !plugins.isEmpty else { return }
    let names = plugins.map { entry -> String in
      let plugin = entry as? [String: Any]
      let words = [plugin?["name"] as? String, plugin?["version"] as? String].compactMap { $0 }
      return words.isEmpty ? "(unnamed)" : Self.shown(words.joined(separator: " "))
    }
    let consumer = ((pact["consumer"] as? [String: Any])?["name"] as? String).map(Self.shown) ?? "an unnamed consumer"
    throw .invalidOptions(.init(
      reason:
        "the pact between \(consumer) and \(pactProvider.map(Self.shown) ?? "an unnamed provider") needs the Pact plugin"
        + (names.count == 1 ? " " : "s ") + names.joined(separator: ", ")
        + ", which the Pact core would download and run if it is not installed; "
        + "pass Options(allowPlugins: true) to verify it"))
  }

  /// A name from an untrusted pact file, cut to 100 characters, so that a message stays readable.
  private static func shown(_ name: String) -> String {
    name.count > 100 ? String(name.prefix(100)) + "…" : name
  }
}
