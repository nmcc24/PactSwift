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

	@Test("Record", arguments: recordings)
	func record(_ recording: String) throws {
		let (goldenCase, placement) = try #require(Self.lookUp(recording), "No golden case named \(recording)")

		try FileManager.default.createDirectory(at: Self.outputDirectory, withIntermediateDirectories: true)

		// 1.x reports failures with XCTFail, which Swift Testing records only as a warning. Collect them
		// through the MockService's error reporter instead, and record them as issues on this test.
		let failures = FailureCollector()
		record(goldenCase, placement: placement, to: Self.outputDirectory, failures: failures)

		for failure in failures.all {
			Issue.record(Comment(rawValue: failure.message), sourceLocation: failure.sourceLocation)
		}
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
				request.httpBody = try JSONSerialization.data(withJSONObject: concreteBody, options: [])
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

	// MARK: - Failures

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

		init(
			_ slug: String,
			_ value: Any,
			isString: Bool = false,
			path: PactPathParameter? = nil,
			state: ProviderState? = nil,
			excluding excluded: [Placement] = [],
			wrapsBody: Bool = true,
			queryValues: [Any]? = nil
		) {
			self.slug = slug
			self.value = value
			self.isString = isString
			self.path = path
			self.state = state
			self.excluded = excluded
			self.wrapsBody = wrapsBody
			self.queryValues = queryValues
		}

		var placements: [Placement] {
			var placements: [Placement] = [.body]
			if isString { placements += [.headers, .query] }
			if path != nil { placements.append(.path) }
			return placements.filter { excluded.contains($0) == false }
		}
	}

	// 2020-09-13 12:00:00 UTC. 1.x formats dates in the current time zone, so Scripts/record-golden runs with TZ=UTC;
	// midday also keeps the date the same in every zone from UTC-12 to UTC+11 if it is run without.
	private static let fixedDate = Date(timeIntervalSince1970: 1_599_998_400)

	private static let userState = ProviderState(description: "a user exists", params: ["userId": "100"])

	static let cases: [GoldenCase] = plainCases + matcherCases + generatorCases + nestedCases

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

}
