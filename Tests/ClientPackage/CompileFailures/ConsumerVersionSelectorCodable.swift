// expect-error: conform to 'Encodable'
import Foundation
import PactSwiftVerifier

// PactBroker.ConsumerVersionSelector is not Codable: adding a conformance later would not show as an API break, so this pins it.
func encode() throws -> Data { try JSONEncoder().encode(PactBroker.ConsumerVersionSelector.mainBranch()) }
