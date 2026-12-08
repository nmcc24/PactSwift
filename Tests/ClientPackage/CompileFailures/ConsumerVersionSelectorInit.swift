// expect-error: (initializer is inaccessible|no accessible initializers|missing arguments? for parameter)
import PactSwiftVerifier

// A selector is made only with one of the static functions: the private initialiser removes the memberwise and the
// no-argument ones.
func make() -> PactBroker.ConsumerVersionSelector { PactBroker.ConsumerVersionSelector() }
