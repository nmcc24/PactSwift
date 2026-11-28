//
//  Created by Marko Justinek on 5/8/2023.
//  Copyright © 2023 Marko Justinek. All rights reserved.
//
//  Permission to use, copy, modify, and/or distribute this software for any
//  purpose with or without fee is hereby granted, provided that the above
//  copyright notice and this permission notice appear in all copies.
//
//  THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
//  WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
//  MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
//  SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
//  WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
//  ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR
//  IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
//

import Foundation
import XCTest

#if compiler(>=5.5)
@_implementationOnly import PactSwiftMockServer
#else
import PactSwiftMockServer
#endif

extension MockService {

	/// Check there are no invalid interactions
	func checkForInvalidInteractions(_ interactions: [Interaction], file: FileString? = nil, line: UInt? = nil) -> Bool {
		let errors = interactions.flatMap(\.encodingErrors)
		for error in errors {
			failWith(error.localizedDescription, file: file, line: line)
		}
		return errors.isEmpty == false
	}

	/// Writes a Pact contract file in JSON format
	///
	/// - parameter completion: Result of the writing the Pact contract to JSON
	///
	/// By default Pact contracts are written to `/tmp/pacts` folder.
	/// Set `PACT_OUTPUT_DIR` to `$(PATH)/to/desired/dir/` in `Build` phase of your `Scheme` to change the location.
	///
	func finalize(file: FileString? = nil, line: UInt? = nil, completion: ((Result<String, MockServerError>) -> Void)? = nil) {
		// The failure is reported by the caller, in the `file` and at the `line` of the test.
		completion?(writePactFile())
	}

	/// Spins up a Mock Server with the provided Pact data.
	///
	/// If the Mock Server fails to start, a fresh one is tried on another port, up to `Constants.kMockServerStartAttempts` times.
	/// Any other failure is returned straight away.
	///
	func startMockServer(pact: Data) -> Result<MockServer, MockServerError> {
		Retry.attempt(upTo: Constants.kMockServerStartAttempts, while: { $0 == .failedToStart }) { attempt in
			// Each `MockServer` picks its own port
			let mockServer = MockServer()

			// `MockServer` calls its completion block before it returns
			var result: Result<MockServer, MockServerError> = .failure(.unknown)
			mockServer.setup(pact: pact, protocol: transferProtocolScheme) {
				result = $0.map { _ in mockServer }
			}

			if case .failure(let error) = result {
				Logger.log(message: "Mock server setup attempt \(attempt) of \(Constants.kMockServerStartAttempts) failed: \(error.description)")
			}
			return result
		}
	}

	/// Writes a Pact contract file in JSON format with all the interactions this `MockService` has received.
	///
	/// Writing the file needs a running Mock Server. If it fails to start, a fresh one is tried on another port,
	/// up to `Constants.kMockServerStartAttempts` times. Nothing is written by an attempt that failed to start.
	///
	func writePactFile() -> Result<String, MockServerError> {
		// Gather all the interactions this MockService has received to set up and prepare Pact data with them all
		pact.interactions = interactions.filter { $0.encodingErrors.isEmpty }

		// Validate the Pact `Data` is hunky dory
		guard let pactData = pact.data else {
			return .failure(.nullPointer)
		}

		return Retry.attempt(upTo: Constants.kMockServerStartAttempts, while: { $0 == .failedToStart }) { attempt in
			// Spin up a fresh Mock Server with a directory to write to
			let mockServer = MockServer(directory: pactsDirectory, merge: self.merge)

			// Ask Mock Server to do the actual Pact file writing to disk. It calls its completion block before it returns.
			var result: Result<String, MockServerError> = .failure(.unknown)
			mockServer.finalize(pact: pactData) {
				result = $0
			}

			if case .failure(let error) = result {
				Logger.log(message: "Writing pact file attempt \(attempt) of \(Constants.kMockServerStartAttempts) failed: \(error.description)")
			}
			return result
		}
	}

	/// Waits for test to be completed and fails if timed out
	func waitForPactTestWith(timeout: TimeInterval, file: FileString?, line: UInt?, action: (@escaping () -> Void) -> Void) {
		let expectation = XCTestExpectation(description: "waitForPactTest")
		action {
			expectation.fulfill()
		}

		let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
		if result != .completed {
			let message = "Test did not complete within \(timeout) second timeout! Did you run testCompleted() block?"
			if let file = file, let line = line {
				errorReporter.reportFailure(message, file: file, line: line)
			} else {
				errorReporter.reportFailure(message)
			}
		}
	}

	/// Fail the test and raise the failure in `file` at `line`
	func failWith(_ message: String, file: FileString? = nil, line: UInt? = nil) {
		if let file = file, let line = line {
			errorReporter.reportFailure(message, file: file, line: line)
		} else {
			errorReporter.reportFailure(message)
		}
	}
}

// MARK: - Retry

/// Repeats an operation that failed for a reason worth trying again
enum Retry {

	/// Runs `operation` until it succeeds, fails with an error that should not be retried, or runs out of attempts.
	///
	/// - Parameters:
	///   - maxAttempts: The most times `operation` is run. It is always run at least once.
	///   - shouldRetry: Whether the failure is worth another attempt
	///   - operation: The work to do. It is passed the number of the attempt, starting at `1`.
	///
	/// - Returns: The first success, or the failure of the last attempt
	///
	static func attempt<Success, Failure: Error>(
		upTo maxAttempts: Int,
		while shouldRetry: (Failure) -> Bool,
		_ operation: (_ attempt: Int) -> Result<Success, Failure>
	) -> Result<Success, Failure> {
		var attempt = 1
		while true {
			let result = operation(attempt)
			guard case .failure(let error) = result, attempt < maxAttempts, shouldRetry(error) else {
				return result
			}
			attempt += 1
		}
	}

}
