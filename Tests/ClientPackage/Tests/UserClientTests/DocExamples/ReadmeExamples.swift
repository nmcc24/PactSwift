import Foundation
import PactSwift

// The smaller regions of README.md. A region that is a snippet of statements sits in a function that is never
// called, so it is compiled but not run.

private func pactDirectoryExample() {
  // docs: begin pact-directory
  let pactDirectory = URL(filePath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "Pacts", directoryHint: .isDirectory)
  let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)
  // docs: end pact-directory
  _ = pact
}
