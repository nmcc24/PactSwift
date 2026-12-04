// expect-error: (inaccessible due to 'package' protection level|extra argument|incorrect argument label|no exact matches|cannot be constructed)
import Foundation
import PactSwiftVerifier

// The initialiser that the package's own tests use to build a broker with provider tags is `package`, so a client
// cannot call it. The public one that takes `providerTags:` is deprecated.
func make() -> PactBroker {
  PactBroker(withProviderTags: ["x"], url: URL(filePath: "/b"), auth: .token(.init("t")), providerName: "P")
}
