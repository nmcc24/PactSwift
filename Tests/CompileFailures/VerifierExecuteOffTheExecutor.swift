// expect-error: actor-isolated instance method 'execute
import PactFFI

func executeOffTheExecutor(_ executor: VerifierExecutor, _ plan: VerifierPlan) throws {
  _ = try executor.execute(plan, application: "a", version: "1")
}
