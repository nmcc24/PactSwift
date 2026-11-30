//
//  Records the pact files that PactSwift 1.x writes for every matcher and example generator.
//
//  These "golden" files are the reference the 2.0 rewrite is compared against. The suite only runs
//  when `PACTSWIFT_RECORD_GOLDEN=1` is set; in every other run it is disabled, so the normal test suite
//  is not slower and writes nothing. Run `Scripts/record-golden` on a Mac to (re)record.
//
//  Each case and placement is its own test and is written to its own pact file, `<case>-<placement>.json`,
//  where the consumer is the case name and the provider is the placement (`body`, `headers`, `query` or `path`).
//
//  Each scenario is its own test too, and is written to `<scenario>-scenario.json`. A scenario holds several interactions
//  of one consumer and provider pair, so it can vary the method, status, provider states and which side holds the matchers.
//
//  The suite also writes `expected-files.txt`, the name of every pact file a complete run produces, so that
//  Scripts/record-golden can check it got exactly those files.
//

import Foundation
import Testing

@testable import PactSwift

@Suite(
	"Golden pact recording",
	.serialized,
	.enabled(
		if: ProcessInfo.processInfo.environment["PACTSWIFT_RECORD_GOLDEN"] == "1",
		"Golden pact recording is opt-in. Set PACTSWIFT_RECORD_GOLDEN=1 (see Scripts/record-golden)."
	)
)
struct GoldenRecordingTests {

	// MARK: - Test

	/// One argument per case and placement, as `<case>-<placement>`, so each is reported on its own.
	static let recordings: [String] = cases.flatMap { goldenCase in
		goldenCase.placements.map { "\(goldenCase.slug)-\($0.rawValue)" }
	}

	/// One argument per scenario, which is written to `<scenario>-scenario.json`.
	static let scenarioRecordings: [String] = scenarios.map { $0.slug }

	/// The name of the pact file each recording writes. `MockService` names it `<consumer>-<provider>.json`.
	static let expectedFileNames: [String] = recordings.map { "\($0).json" } + scenarioRecordings.map { "\($0)-\(scenarioProvider).json" }

	static let manifestName = "expected-files.txt"
	static let scenarioProvider = "scenario"

	@Test("Record", arguments: recordings)
	func record(_ recording: String) throws {
		let (goldenCase, placement) = try #require(Self.lookUp(recording), "No golden case named \(recording)")

		try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)

		// A file left from an earlier run must not count as this recording's file.
		let file = Self.outputDirectory.appendingPathComponent("\(recording).json")
		try? FileManager.default.removeItem(at: file)

		// 1.x reports failures with XCTFail, which Swift Testing records only as a warning. Collect them
		// through the MockService's error reporter instead, and record them as issues on this test.
		let failures = FailureCollector()
		record(goldenCase, placement: placement, to: Self.outputDirectory, failures: failures)

		for failure in failures.all {
			Issue.record(Comment(rawValue: failure.message), sourceLocation: failure.sourceLocation)
		}
		#expect(FileManager.default.fileExists(atPath: file.path), "\(file.lastPathComponent) was not written")
	}

	@Test("Record scenario", arguments: scenarioRecordings)
	func recordScenario(_ slug: String) throws {
		let scenario = try #require(Self.scenarios.first { $0.slug == slug }, "No golden scenario named \(slug)")

		try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)

		let file = Self.outputDirectory.appendingPathComponent("\(slug)-\(Self.scenarioProvider).json")
		try? FileManager.default.removeItem(at: file)

		let failures = FailureCollector()
		record(scenario, to: Self.outputDirectory, failures: failures)

		for failure in failures.all {
			Issue.record(Comment(rawValue: failure.message), sourceLocation: failure.sourceLocation)
		}
		#expect(FileManager.default.fileExists(atPath: file.path), "\(file.lastPathComponent) was not written")
	}

	/// Lists every pact file a complete run writes, for Scripts/record-golden to compare with what it finds.
	@Test("Write the manifest of expected files")
	func writeManifest() throws {
		// 1.x formats dates with a default DateFormatter, so in the current locale and time zone. Scripts/record-golden
		// pins the time zone; the locale comes from the user's settings, so fail on one whose calendar or digits would
		// change the recorded dates.
		let formatter = DateFormatter()
		formatter.dateFormat = "yyyy-MM-dd HH:mm"
		#expect(
			formatter.string(from: Self.fixedDate) == "2020-09-13 12:00",
			"Record with TZ=UTC and a locale using the Gregorian calendar and Western digits (see Scripts/record-golden)"
		)

		let names = Self.expectedFileNames
		#expect(Set(names).count == names.count, "Two recordings write the same pact file")

		try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)
		let manifest = Self.outputDirectory.appendingPathComponent(Self.manifestName)
		try (names.sorted().joined(separator: "\n") + "\n").write(to: manifest, atomically: true, encoding: .utf8)
		#expect(FileManager.default.fileExists(atPath: manifest.path), "\(Self.manifestName) was not written")
	}

	private static func lookUp(_ recording: String) -> (GoldenCase, Placement)? {
		for goldenCase in cases {
			for placement in goldenCase.placements where "\(goldenCase.slug)-\(placement.rawValue)" == recording {
				return (goldenCase, placement)
			}
		}
		return nil
	}

	// MARK: - Recording

	private let session = URLSession(configuration: .ephemeral)

	private static var outputDirectory: URL {
		if let path = ProcessInfo.processInfo.environment["PACT_OUTPUT_DIR"], path.isEmpty == false {
			return URL(fileURLWithPath: path, isDirectory: true)
		}
		// Tests/Golden/GoldenRecordingTests.swift -> Tests/Fixtures/golden-1x
		return URL(fileURLWithPath: #filePath)
			.deletingLastPathComponent()
			.deletingLastPathComponent()
			.appendingPathComponent("Fixtures", isDirectory: true)
			.appendingPathComponent("golden-1x", isDirectory: true)
	}

	private func record(_ goldenCase: GoldenCase, placement: Placement, to directory: URL, failures: FailureCollector) {
		let mockService = MockService(
			consumer: goldenCase.slug,
			provider: placement.rawValue,
			directory: directory,
			merge: false,
			errorReporter: failures
		)
		let value = goldenCase.value
		let basePath = "/golden/\(goldenCase.slug)"

		var method = PactHTTPMethod.GET
		var methodName = "GET"
		var path: PactPathParameter = basePath
		var query: [String: [Any]]?
		var requestHeaders: [String: Any]?
		var requestBody: Any?
		var responseHeaders: [String: Any]?
		var responseBody: Any?

		switch placement {
		case .body:
			method = .POST
			methodName = "POST"
			requestHeaders = ["Content-Type": "application/json"]
			requestBody = goldenCase.wrapsBody ? ["value": value] : value
			responseHeaders = ["Content-Type": "application/json"]
			responseBody = goldenCase.wrapsBody ? ["value": value] : value
		case .headers:
			requestHeaders = ["X-Golden": value]
			responseHeaders = ["X-Golden": value]
		case .query:
			query = ["value": goldenCase.queryValues ?? [value]]
		case .path:
			guard let pathParameter = goldenCase.path else {
				return failures.reportFailure("\(goldenCase.slug) has no path parameter", file: #filePath, line: #line)
			}
			path = pathParameter
		}

		let interaction = mockService.uponReceiving("golden \(goldenCase.slug) in \(placement.rawValue)")
		if let state = goldenCase.state {
			_ = interaction.given(state)
		}
		_ = interaction
			.withRequest(method: method, path: path, query: query, headers: requestHeaders, body: requestBody)
			.willRespondWith(status: 200, headers: responseHeaders, body: responseBody)

		// The request the consumer sends is derived from the same definition, using each matcher's and generator's example value.
		let requestPath = placement == .path ? "\(Self.concrete(goldenCase.path as Any))" : basePath
		let requestQuery = query.map { Self.queryString($0) }
		let concreteBody = requestBody.map { Self.concrete($0) }
		let concreteHeaders = requestHeaders?.mapValues { "\(Self.concrete($0))" }

		mockService.run { [session] baseURL, done in
			guard var components = URLComponents(string: baseURL + requestPath) else {
				failures.reportFailure("Could not build a URL from \(baseURL + requestPath)", file: #filePath, line: #line)
				return done()
			}
			components.percentEncodedQuery = requestQuery

			guard let url = components.url else {
				failures.reportFailure("Could not build a URL for \(goldenCase.slug)", file: #filePath, line: #line)
				return done()
			}

			var request = URLRequest(url: url)
			request.httpMethod = methodName
			concreteHeaders?.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
			if let concreteBody = concreteBody {
				request.httpBody = try JSONSerialization.data(withJSONObject: concreteBody, options: [.fragmentsAllowed])
			}

			session.dataTask(with: request) { _, response, error in
				if error != nil || (response as? HTTPURLResponse)?.statusCode != 200 {
					failures.reportFailure("\(goldenCase.slug) (\(placement.rawValue)) failed: \(String(describing: error)) \(String(describing: response))", file: #filePath, line: #line)
				}
				done()
			}
			.resume()
		}
	}

	private func record(_ scenario: Scenario, to directory: URL, failures: FailureCollector) {
		let mockService = MockService(
			consumer: scenario.slug,
			provider: Self.scenarioProvider,
			directory: directory,
			merge: false,
			errorReporter: failures
		)

		var interactions: [Interaction] = []
		for exchange in scenario.exchanges {
			let interaction = mockService.uponReceiving(exchange.description)
			switch exchange.given {
			case .noState:
				break
			case .text(let state):
				_ = interaction.given(state)
			case .states(let states):
				_ = interaction.given(states)
			}
			_ = interaction
				.withRequest(method: exchange.method, path: exchange.path, query: exchange.query, headers: exchange.requestHeaders, body: exchange.requestBody)
				.willRespondWith(status: exchange.status, headers: exchange.responseHeaders, body: exchange.responseBody)
			interactions.append(interaction)
		}

		// One mock server run verifies all the interactions, so they are written to one pact file.
		let remaining = Countdown(scenario.exchanges.count)
		mockService.run(verify: interactions) { [session] baseURL, done in
			for exchange in scenario.exchanges {
				let request: URLRequest
				do {
					request = try Self.urlRequest(for: exchange, baseURL: baseURL)
				} catch {
					failures.reportFailure("Could not build the request \"\(exchange.description)\" of \(scenario.slug): \(error)", file: #filePath, line: #line)
					if remaining.finishOne() { done() }
					continue
				}

				session.dataTask(with: request) { _, response, error in
					if error != nil || (response as? HTTPURLResponse)?.statusCode != exchange.status {
						failures.reportFailure("\(scenario.slug) \"\(exchange.description)\" failed: \(String(describing: error)) \(String(describing: response))", file: #filePath, line: #line)
					}
					if remaining.finishOne() { done() }
				}
				.resume()
			}
		}
	}

	/// The request the consumer sends for an exchange, derived from the same definition using each matcher's and generator's example value.
	private static func urlRequest(for exchange: Exchange, baseURL: String) throws -> URLRequest {
		let requestPath = "\(concrete(exchange.path as Any))"
		guard var components = URLComponents(string: baseURL + requestPath) else {
			throw URLError(.badURL)
		}
		components.percentEncodedQuery = exchange.query.map { queryString($0) }
		guard let url = components.url else {
			throw URLError(.badURL)
		}

		var request = URLRequest(url: url)
		request.httpMethod = exchange.method.method.uppercased()
		exchange.requestHeaders?.forEach { request.setValue("\(concrete($0.value))", forHTTPHeaderField: $0.key) }
		if let body = exchange.requestBody {
			request.httpBody = try JSONSerialization.data(withJSONObject: concrete(body), options: [.fragmentsAllowed])
		}
		return request
	}

	// MARK: - Failures

	/// Counts the requests of a scenario that have finished, from whichever thread they finish on.
	final class Countdown: @unchecked Sendable {

		private let lock = NSLock()
		private var remaining: Int

		init(_ count: Int) {
			remaining = count
		}

		/// - Returns: `true` for the call that finishes the last request.
		func finishOne() -> Bool {
			lock.lock()
			defer { lock.unlock() }
			remaining -= 1
			return remaining == 0
		}
	}

	/// Collects the failures 1.x reports, from whichever thread reports them, so the test can record them as issues.
	final class FailureCollector: ErrorReportable {

		struct Failure {
			let message: String
			let sourceLocation: SourceLocation
		}

		private let lock = NSLock()
		private var failures: [Failure] = []

		var all: [Failure] {
			lock.lock()
			defer { lock.unlock() }
			return failures
		}

		/// 1.x calls this when it has no file and line of the test (for example a pact it cannot encode).
		func reportFailure(_ message: String) {
			reportFailure(message, file: #filePath, line: #line)
		}

		func reportFailure(_ message: String, file: FileString, line: UInt) {
			let filePath = "\(file)"
			let fileName = URL(fileURLWithPath: filePath).lastPathComponent
			let failure = Failure(
				message: message,
				sourceLocation: SourceLocation(fileID: "PactSwiftTests/\(fileName)", filePath: filePath, line: Int(line), column: 1)
			)
			lock.lock()
			failures.append(failure)
			lock.unlock()
		}
	}

	// MARK: - Helpers

	/// Replaces matchers and example generators with their example values so a real request can be made.
	private static func concrete(_ element: Any) -> Any {
		switch element {
		case is Matcher.MatchNull:
			return NSNull()
		case let matcher as MatchingRuleExpressible:
			return concrete(matcher.value)
		case let generator as ExampleGeneratorExpressible:
			return concrete(generator.value)
		case let dictionary as [String: Any]:
			return dictionary.mapValues { concrete($0) }
		case let array as [Any]:
			return array.map { concrete($0) }
		case let decimal as Decimal:
			return NSDecimalNumber(decimal: decimal)
		case let hashable as AnyHashable where type(of: element) == AnyHashable.self:
			// `Matcher.OneOf` keeps its example as `AnyHashable`. Any `Hashable` value casts to `AnyHashable`,
			// so only unwrap a real `AnyHashable` box, or a `String` would recurse forever.
			return concrete(hashable.base)
		default:
			// `Matcher.OneOf` boxes its example in an `Optional`: unwrap it, or headers and query get "Optional(...)"
			let mirror = Mirror(reflecting: element)
			if mirror.displayStyle == .optional {
				return mirror.children.first.map { concrete($0.value) } ?? NSNull()
			}
			return element
		}
	}

	private static func queryString(_ query: [String: [Any]]) -> String {
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-._~")
		return query
			.sorted { $0.key < $1.key }
			.flatMap { key, values in
				values.map { value -> String in
					let encoded = "\(concrete(value))".addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
					return "\(key)=\(encoded)"
				}
			}
			.joined(separator: "&")
	}

	// MARK: - Cases

	enum Placement: String {
		case body
		case headers
		case query
		case path
	}

	struct GoldenCase {
		let slug: String
		let value: Any
		/// Scalar string examples can also go in headers and query; other types only make sense in a body.
		let isString: Bool
		let path: PactPathParameter?
		let state: ProviderState?
		/// Placements left out for this case, each with the reason at the case.
		let excluded: [Placement]
		/// Whether the body placement wraps the value in `{"value": ...}`. Off for a top-level array body.
		let wrapsBody: Bool
		/// The values of the `value` query key, when it has several. Defaults to `[value]`.
		let queryValues: [Any]?
		/// Matchers whose example is not a string, which 1.x also accepts in headers and query (the example is sent as text).
		let headersAndQuery: Bool

		init(
			_ slug: String,
			_ value: Any,
			isString: Bool = false,
			path: PactPathParameter? = nil,
			state: ProviderState? = nil,
			excluding excluded: [Placement] = [],
			wrapsBody: Bool = true,
			queryValues: [Any]? = nil,
			headersAndQuery: Bool = false
		) {
			self.slug = slug
			self.value = value
			self.isString = isString
			self.path = path
			self.state = state
			self.excluded = excluded
			self.wrapsBody = wrapsBody
			self.queryValues = queryValues
			self.headersAndQuery = headersAndQuery
		}

		var placements: [Placement] {
			var placements: [Placement] = [.body]
			if isString || headersAndQuery { placements += [.headers, .query] }
			if path != nil { placements.append(.path) }
			return placements.filter { excluded.contains($0) == false }
		}
	}

	/// One interaction of a scenario, with its own method, status, provider states, and matchers on either side.
	struct Exchange {

		enum Given {
			case noState
			/// `given("string")`
			case text(String)
			/// `given([ProviderState])`, with parameters
			case states([ProviderState])
		}

		let description: String
		let given: Given
		let method: PactHTTPMethod
		let path: PactPathParameter
		let query: [String: [Any]]?
		let requestHeaders: [String: Any]?
		let requestBody: Any?
		let status: Int
		let responseHeaders: [String: Any]?
		let responseBody: Any?

		init(
			_ description: String,
			given: Given = .noState,
			method: PactHTTPMethod = .GET,
			path: PactPathParameter,
			query: [String: [Any]]? = nil,
			requestHeaders: [String: Any]? = nil,
			requestBody: Any? = nil,
			status: Int = 200,
			responseHeaders: [String: Any]? = nil,
			responseBody: Any? = nil
		) {
			self.description = description
			self.given = given
			self.method = method
			self.path = path
			self.query = query
			self.requestHeaders = requestHeaders
			self.requestBody = requestBody
			self.status = status
			self.responseHeaders = responseHeaders
			self.responseBody = responseBody
		}
	}

	/// Several interactions between one consumer and provider, written to one pact file. Give each a path of its own under `/golden/<slug>`.
	struct Scenario {
		let slug: String
		let exchanges: [Exchange]

		init(_ slug: String, _ exchanges: [Exchange]) {
			self.slug = slug
			self.exchanges = exchanges
		}
	}

	// 2020-09-13 12:00:00 UTC. 1.x formats dates in the current time zone, so Scripts/record-golden runs with TZ=UTC;
	// midday also keeps the date the same in every zone from UTC-12 to UTC+11 if it is run without.
	private static let fixedDate = Date(timeIntervalSince1970: 1_599_998_400)

	private static let userState = ProviderState(description: "a user exists", params: ["userId": "100"])

	static let cases: [GoldenCase] = plainCases + matcherCases + generatorCases + nestedCases + rootCases + containerCases + eachKeyLikeCases + nonStringCases

	// Plain values with no matcher, as the baseline for every placement
	static let plainCases: [GoldenCase] = [
		GoldenCase("plainString", "plain text", isString: true, path: "/golden/plainString/abc123"),
		// Only the query placement takes several values for one key
		GoldenCase("plainQueryMultiple", "first", isString: true, excluding: [.body, .headers], queryValues: ["first", "second", "third"]),
		GoldenCase("plainArrayBody", ["text", 1, 2.5, true, ["nested": "object"]] as [Any], wrapsBody: false),
	]

	// One case per 1.x matcher
	static let matcherCases: [GoldenCase] = [
		GoldenCase("somethingLike", Matcher.SomethingLike("some text"), isString: true),
		GoldenCase("integerLike", Matcher.IntegerLike(42)),
		GoldenCase("decimalLike", Matcher.DecimalLike(Decimal(string: "12.5")!)),
		GoldenCase("equalTo", Matcher.EqualTo("fixed value"), isString: true),
		GoldenCase("matchNull", Matcher.MatchNull()),
		GoldenCase(
			"regexLike",
			Matcher.RegexLike(value: "2020-04-27", pattern: #"^\d{4}-\d{2}-\d{2}$"#),
			isString: true,
			path: Matcher.RegexLike(value: "/golden/regexLike/abc123", pattern: #"^/golden/regexLike/\w+$"#)
		),
		GoldenCase("eachLike", Matcher.EachLike("element")),
		// No query placement for IncludesLike: 1.x writes the query value as `value=["Jane has a pony"]&value=["Jane has a pony"]`
		// (the example wrapped in an array, twice), so its mock server rejects every request and no pact file is written.
		GoldenCase("includesAnd", Matcher.IncludesLike("Jane", "pony", combine: .AND, generate: "Jane has a pony"), isString: true, excluding: [.query]),
		GoldenCase("includesOr", Matcher.IncludesLike("Jane", "John", combine: .OR, generate: "Jane has a pony"), isString: true, excluding: [.query]),
		GoldenCase("oneOf", Matcher.OneOf(values: ["red", "green", "blue"]), isString: true),
		GoldenCase("eachKeyLike", ["abc": Matcher.EachKeyLike(["field1": Matcher.SomethingLike("value1"), "field2": Matcher.IntegerLike(123)])]),
		GoldenCase(
			"fromProviderState",
			Matcher.FromProviderState(parameter: "${userName}", value: .string("jane")),
			isString: true,
			path: Matcher.FromProviderState(parameter: "/golden/fromProviderState/${userId}", value: .string("/golden/fromProviderState/100")),
			state: userState
		),
		GoldenCase("fromProviderStateInt", Matcher.FromProviderState(parameter: "${userId}", value: .int(100)), state: userState),
		GoldenCase("fromProviderStateDecimal", Matcher.FromProviderState(parameter: "${price}", value: .decimal(Decimal(string: "9.95")!)), state: userState),
		GoldenCase("fromProviderStateBool", Matcher.FromProviderState(parameter: "${active}", value: .bool(true)), state: userState),
		GoldenCase("fromProviderStateDouble", Matcher.FromProviderState(parameter: "${ratio}", value: .double(0.25)), state: userState),
		// No `.float` case: 1.x accepts `FromProviderState(parameter:value: .float(...))` but cannot encode a `Float`
		// ("Error preparing pact! A key or value in the structure does not conform to 'Encodable' protocol"), so it writes no pact.
		// Non-string examples, body only
		GoldenCase("somethingLikeInt", Matcher.SomethingLike(42)),
		GoldenCase("somethingLikeBool", Matcher.SomethingLike(true)),
		GoldenCase("equalToInt", Matcher.EqualTo(7)),
		GoldenCase("oneOfInt", Matcher.OneOf(values: [1, 2])),
	]

	// One case per 1.x example generator (and each UUID format)
	static let generatorCases: [GoldenCase] = [
		GoldenCase("randomInt", ExampleGenerator.RandomInt(min: 10, max: 99)),
		GoldenCase("randomIntDefault", ExampleGenerator.RandomInt()),
		GoldenCase("randomDecimal", ExampleGenerator.RandomDecimal(digits: 6)),
		GoldenCase("randomHexadecimal", ExampleGenerator.RandomHexadecimal(digits: 8), isString: true),
		GoldenCase("randomStringSize", ExampleGenerator.RandomString(size: 12), isString: true),
		GoldenCase("randomStringRegex", ExampleGenerator.RandomString(regex: #"\d{3}-[a-z]{2}"#), isString: true),
		GoldenCase("randomUuidSimple", ExampleGenerator.RandomUUID(format: .simple), isString: true),
		GoldenCase("randomUuidLower", ExampleGenerator.RandomUUID(format: .lowercaseHyphenated), isString: true),
		GoldenCase("randomUuidUpper", ExampleGenerator.RandomUUID(format: .uppercaseHyphenated), isString: true),
		GoldenCase("randomUuidUrn", ExampleGenerator.RandomUUID(format: .urn), isString: true),
		GoldenCase("randomBool", ExampleGenerator.RandomBool()),
		GoldenCase("randomDate", ExampleGenerator.RandomDate(), isString: true),
		GoldenCase("randomDateFormat", ExampleGenerator.RandomDate(format: "dd/MM/yyyy"), isString: true),
		GoldenCase("randomTime", ExampleGenerator.RandomTime(), isString: true),
		GoldenCase("randomTimeFormat", ExampleGenerator.RandomTime(format: "HH:mm"), isString: true),
		GoldenCase("randomDateTime", ExampleGenerator.RandomDateTime(), isString: true),
		GoldenCase("randomDateTimeFormat", ExampleGenerator.RandomDateTime(format: "yyyy-MM-dd HH:mm:ss"), isString: true),
		GoldenCase("dateTime", ExampleGenerator.DateTime(format: "yyyy-MM-dd", use: fixedDate), isString: true),
		GoldenCase("dateTimeExpression", ExampleGenerator.DateTimeExpression(expression: "today + 1 day", format: "yyyy-MM-dd"), isString: true),
	]

	// Matchers and generators combined and nested
	static let nestedCases: [GoldenCase] = [
		GoldenCase("eachLikeMin", Matcher.EachLike("element", min: 2, count: 3)),
		GoldenCase("eachLikeMax", Matcher.EachLike("element", max: 3, count: 2)),
		GoldenCase("eachLikeMinMax", Matcher.EachLike("element", min: 1, max: 4, count: 2)),
		GoldenCase(
			"eachLikeObjects",
			Matcher.EachLike(
				[
					"id": Matcher.IntegerLike(1),
					"name": Matcher.SomethingLike("Jane"),
					"email": Matcher.RegexLike(value: "jane@example.com", pattern: #"^[^@]+@[^@]+$"#),
					"price": Matcher.DecimalLike(Decimal(string: "1.5")!),
					"deleted": Matcher.MatchNull(),
				],
				min: 2,
				count: 2
			)
		),
		GoldenCase(
			"eachLikeNested",
			Matcher.EachLike(
				[
					"name": Matcher.SomethingLike("Jane"),
					"children": Matcher.EachLike(["age": Matcher.IntegerLike(7), "toys": Matcher.EachLike("ball", min: 0)], min: 1),
				],
				max: 5
			)
		),
		GoldenCase(
			"eachLikeObjectsGenerators",
			Matcher.EachLike(
				[
					"id": ExampleGenerator.RandomUUID(),
					"count": ExampleGenerator.RandomInt(min: 1, max: 9),
					"created": ExampleGenerator.RandomDateTime(),
					"state": Matcher.FromProviderState(parameter: "${state}", value: .string("open")),
				],
				min: 1
			),
			state: userState
		),
		GoldenCase(
			"eachLikeIncludes",
			Matcher.EachLike(
				[
					"allOf": Matcher.IncludesLike("Jane", "pony", combine: .AND, generate: "Jane has a pony"),
					"anyOf": Matcher.IncludesLike("Jane", "John", combine: .OR, generate: "Jane has a pony"),
				],
				min: 1
			)
		),
		GoldenCase(
			"objectMixed",
			[
				"id": Matcher.IntegerLike(1),
				"tags": Matcher.EachLike("tag", min: 1, max: 3),
				"owner": ["name": Matcher.SomethingLike("Jane"), "role": Matcher.OneOf(values: ["admin", "user"])],
				"lookup": Matcher.EachKeyLike(["code": Matcher.RegexLike(value: "AB12", pattern: #"^[A-Z]{2}\d{2}$"#)]),
			]
		),
	]


	// A matcher as the whole body. The body placement does not wrap the value, so the rule paths start at `$`.
	static let rootCases: [GoldenCase] = [
		GoldenCase("rootSomethingLikeObject", Matcher.SomethingLike(["id": Matcher.IntegerLike(1), "name": Matcher.SomethingLike("Jane")] as [String: Any]), wrapsBody: false),
		GoldenCase("rootSomethingLikeScalar", Matcher.SomethingLike("plain text"), wrapsBody: false),
		GoldenCase("rootIntegerLike", Matcher.IntegerLike(42), wrapsBody: false),
		// Rule paths `$` for the array, then `$[*].x` and `$[*].y` for the element's fields
		GoldenCase("rootEachLikeObjects", Matcher.EachLike(["x": Matcher.IntegerLike(1), "y": Matcher.SomethingLike("a")] as [String: Any], min: 1, count: 2), wrapsBody: false),
		GoldenCase("rootEachLikeScalar", Matcher.EachLike("element", min: 2, count: 2), wrapsBody: false),
		// A matcher as the element of a root EachLike: rule paths `$` for the array and `$[*]` for each element
		GoldenCase("rootEachLikeInteger", Matcher.EachLike(Matcher.IntegerLike(1), min: 1, count: 2), wrapsBody: false),
		GoldenCase("rootEachKeyLike", Matcher.EachKeyLike(["field1": Matcher.SomethingLike("value1"), "field2": Matcher.IntegerLike(123)] as [String: Any]), wrapsBody: false),
		// An explicit array at the root: indexed rule paths `$[0]`, `$[1]` and `$[2].x`
		GoldenCase("rootArrayWithMatchers", [Matcher.IntegerLike(1), Matcher.SomethingLike("a"), ["x": Matcher.IntegerLike(2)]] as [Any], wrapsBody: false),
		GoldenCase("rootArrayOfObjects", [["id": Matcher.SomethingLike(19231421)], ["id": Matcher.SomethingLike(49817231)]] as [Any], wrapsBody: false),
	]

	// Explicit arrays holding matchers, EachLike with an array or a matcher as its element, and SomethingLike wrapping containers
	static let containerCases: [GoldenCase] = [
		// Indexed rule paths such as `$.x[0]`
		GoldenCase(
			"arrayWithMatchers",
			[
				"x": [Matcher.IntegerLike(1), Matcher.SomethingLike("a"), Matcher.RegexLike(value: "AB12", pattern: #"^[A-Z]{2}\d{2}$"#)] as [Any],
				"y": [["z": Matcher.DecimalLike(Decimal(string: "1.5")!)], ["z": Matcher.MatchNull()]] as [Any],
				"plain": ["a", 1, true] as [Any],
			] as [String: Any],
			wrapsBody: false
		),
		GoldenCase("arrayNestedArrays", ["rows": [[Matcher.IntegerLike(1), Matcher.IntegerLike(2)], [Matcher.SomethingLike("a")]] as [Any]] as [String: Any]),
		// The element of an EachLike is an array: rule paths `$.value` for the EachLike, then `$.value[*][1]` and
		// `$.value[*][2]` for the matchers inside the element (the plain "a" at index 0 gets none)
		GoldenCase("eachLikeArrayElement", Matcher.EachLike(["a", Matcher.IntegerLike(1), Matcher.SomethingLike("b")] as [Any], min: 1, count: 2)),
		GoldenCase("eachLikeArrayOfArrays", Matcher.EachLike([Matcher.EachLike(Matcher.IntegerLike(1)), Matcher.RegexLike(value: "2021-05-15", pattern: #"\d{4}-\d{2}-\d{2}"#)] as [Any])),
		// The element of an EachLike is another matcher
		GoldenCase("eachLikeMatcherElement", Matcher.EachLike(Matcher.SomethingLike("a"))),
		GoldenCase("eachLikeIntegerElement", Matcher.EachLike(Matcher.IntegerLike(1), min: 2, count: 2)),
		GoldenCase("eachLikeEachLike", Matcher.EachLike(Matcher.EachLike(Matcher.IntegerLike(1), min: 1), min: 1)),
		// SomethingLike wrapping a dictionary or an array with matchers nested inside (the 1.0.1 fix)
		GoldenCase(
			"somethingLikeObject",
			Matcher.SomethingLike(
				[
					"id": Matcher.IntegerLike(1),
					"tags": Matcher.EachLike("tag", min: 1),
					"owner": Matcher.SomethingLike(["name": Matcher.RegexLike(value: "Jane", pattern: #"^[A-Z]\w+$"#)] as [String: Any]),
					"plain": "text",
				] as [String: Any]
			)
		),
		GoldenCase("somethingLikeArray", Matcher.SomethingLike([Matcher.IntegerLike(1), Matcher.SomethingLike("a"), ["k": Matcher.DecimalLike(Decimal(string: "2.5")!)]] as [Any])),
		GoldenCase("somethingLikeEachLike", Matcher.SomethingLike(["items": Matcher.EachLike(["id": Matcher.IntegerLike(1)], min: 1)] as [String: Any])),
	]

	// EachKeyLike nested, inside EachLike, and on two sibling keys. The siblings use different field names: 1.x gives both the same
	// rule path (`*` in place of the key), and the rules of equal fields would collide in an order that changes from run to run.
	static let eachKeyLikeCases: [GoldenCase] = [
		GoldenCase("eachKeyLikeNested", Matcher.EachKeyLike(["outer": Matcher.EachKeyLike(["inner": Matcher.IntegerLike(1)] as [String: Any])] as [String: Any])),
		GoldenCase("eachKeyLikeInEachLike", Matcher.EachLike(["lookup": Matcher.EachKeyLike(["code": Matcher.SomethingLike("AB")] as [String: Any])] as [String: Any], min: 1)),
		GoldenCase(
			"eachKeyLikeSiblings",
			[
				"first": Matcher.EachKeyLike(["code": Matcher.SomethingLike("AB")] as [String: Any]),
				"second": Matcher.EachKeyLike(["count": Matcher.IntegerLike(2)] as [String: Any]),
			] as [String: Any]
		),
		GoldenCase("eachKeyLikeOfEachLike", ["byId": Matcher.EachKeyLike(["tags": Matcher.EachLike("tag", min: 1)] as [String: Any])] as [String: Any]),
	]

	// Matchers with a non-string example in headers and query, where 1.x accepts them. Their example is sent as text.
	// No body placement: integerLike, decimalLike, somethingLikeInt and equalToInt already record the body.
	//
	// 1.x writes the query value of a non-string example wrapped in an array and turned into text (`value=["[42]"]`).
	// For IntegerLike, DecimalLike and EqualTo its mock server then rejects every request ("Unable to match ["[42]"]
	// using Integer") and no pact file is written, so they have no query placement. The SomethingLike query golden
	// does record, but it captures that same bug: its example is the text "[42]", accepted only because a type matcher
	// passes any string. It is the 1.x behaviour to compare against, not a correct pact.
	static let nonStringCases: [GoldenCase] = [
		GoldenCase("headerQueryIntegerLike", Matcher.IntegerLike(42), excluding: [.body, .query], headersAndQuery: true),
		GoldenCase("headerQueryDecimalLike", Matcher.DecimalLike(Decimal(string: "12.5")!), excluding: [.body, .query], headersAndQuery: true),
		GoldenCase("headerQuerySomethingLikeInt", Matcher.SomethingLike(42), excluding: [.body], headersAndQuery: true),
		GoldenCase("headerQueryEqualToInt", Matcher.EqualTo(7), excluding: [.body, .query], headersAndQuery: true),
	]

	// MARK: - Scenarios

	private static let json: [String: Any] = ["Content-Type": "application/json"]

	static let scenarios: [Scenario] = [
		// Other methods and statuses, in one pact file
		Scenario("methodsAndStatuses", [
			Exchange(
				"create a user",
				method: .POST,
				path: "/golden/methodsAndStatuses/users",
				requestHeaders: json,
				requestBody: ["name": Matcher.SomethingLike("Jane")],
				status: 201,
				responseHeaders: json,
				responseBody: ["id": Matcher.IntegerLike(1), "name": Matcher.SomethingLike("Jane")] as [String: Any]
			),
			Exchange(
				"replace a user",
				method: .PUT,
				path: "/golden/methodsAndStatuses/users/1",
				requestHeaders: json,
				requestBody: ["name": Matcher.SomethingLike("Jane"), "age": Matcher.IntegerLike(30)] as [String: Any],
				responseHeaders: json,
				responseBody: ["id": Matcher.IntegerLike(1)]
			),
			Exchange(
				"update a user",
				method: .PATCH,
				path: "/golden/methodsAndStatuses/users/2",
				requestHeaders: json,
				requestBody: ["age": Matcher.IntegerLike(31)],
				responseHeaders: json,
				responseBody: ["id": Matcher.IntegerLike(2), "age": Matcher.IntegerLike(31)] as [String: Any]
			),
			Exchange("delete a user", method: .DELETE, path: "/golden/methodsAndStatuses/users/3", status: 204),
			Exchange(
				"find a user that does not exist",
				path: "/golden/methodsAndStatuses/users/4",
				status: 404,
				responseHeaders: json,
				responseBody: ["error": Matcher.SomethingLike("not found"), "code": Matcher.IntegerLike(404)] as [String: Any]
			),
		]),

		// `given("string")`, provider states with and without params, and several states on one interaction
		Scenario("providerStates", [
			Exchange("without a state", path: "/golden/providerStates/none"),
			Exchange("with a state description", given: .text("a user exists"), path: "/golden/providerStates/text"),
			Exchange(
				"with one state and params",
				given: .states([ProviderState(description: "a user exists", params: ["userId": "100"])]),
				path: "/golden/providerStates/one",
				responseBody: ["id": Matcher.FromProviderState(parameter: "${userId}", value: .int(100))]
			),
			Exchange(
				"with several states and params",
				given: .states([
					ProviderState(description: "a user exists", params: ["userId": "100", "role": "admin"]),
					ProviderState(description: "the user has orders", params: ["count": "2"]),
					ProviderState(description: "the shop is open", params: [:]),
				]),
				path: "/golden/providerStates/several"
			),
		]),

		// Matchers only on the request: the response is plain
		Scenario("requestOnlyMatchers", [
			Exchange(
				"matchers in the request",
				method: .POST,
				path: Matcher.RegexLike(value: "/golden/requestOnlyMatchers/abc123", pattern: #"^/golden/requestOnlyMatchers/\w+$"#),
				query: ["q": [Matcher.SomethingLike("x")]],
				requestHeaders: json,
				requestBody: ["id": Matcher.IntegerLike(1), "tags": Matcher.EachLike("tag", min: 1)] as [String: Any],
				responseBody: ["ok": true, "id": 1] as [String: Any]
			),
		]),

		// Example generators on both sides: in the request body and a request header, in the response body
		// (including inside EachLike), and a string generator in the query
		Scenario("generators", [
			Exchange(
				"create an order with generated values",
				method: .POST,
				path: "/golden/generators/orders",
				requestHeaders: ["Content-Type": "application/json", "X-Request-Id": ExampleGenerator.RandomUUID(format: .lowercaseHyphenated)] as [String: Any],
				requestBody: ["reference": ExampleGenerator.RandomString(size: 8), "createdAt": ExampleGenerator.RandomDateTime()] as [String: Any],
				status: 201,
				responseHeaders: json,
				responseBody: [
					"id": ExampleGenerator.RandomInt(min: 1, max: 99),
					"token": ExampleGenerator.RandomHexadecimal(digits: 8),
					"date": ExampleGenerator.DateTime(format: "yyyy-MM-dd", use: fixedDate),
				] as [String: Any]
			),
			Exchange(
				"list orders",
				path: "/golden/generators/orders",
				query: ["cursor": [ExampleGenerator.RandomHexadecimal(digits: 6)]],
				responseHeaders: json,
				responseBody: ["items": Matcher.EachLike(["id": ExampleGenerator.RandomUUID(), "paid": ExampleGenerator.RandomBool()] as [String: Any], min: 1)]
			),
		]),

		// Matchers only on the response: the request is plain
		Scenario("responseOnlyMatchers", [
			Exchange(
				"matchers in the response",
				path: "/golden/responseOnlyMatchers/items",
				query: ["q": ["x"]],
				responseHeaders: ["Content-Type": "application/json", "X-Count": Matcher.IntegerLike(2)] as [String: Any],
				responseBody: ["items": Matcher.EachLike(["id": Matcher.IntegerLike(1)], min: 1), "total": Matcher.IntegerLike(1)] as [String: Any]
			),
		]),
	]

}
