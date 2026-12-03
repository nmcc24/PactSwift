          set -o pipefail
          bundle="$RUNNER_TEMP/simulator-tests.xcresult"
          rm -rf "$bundle" "$RUNNER_TEMP/simulator-diagnostics" "$RUNNER_TEMP/summary.json" \
            "$RUNNER_TEMP/simulator-tests.json" "$RUNNER_TEMP/simulator-status" "$RUNNER_TEMP/top.pid"
          date -u +%s >"$RUNNER_TEMP/simulator-launched-at"
          # A low-rate CPU log for the next run's diagnosis. It never affects the status.
          top -l 0 -s 10 -n 8 -o cpu >"$RUNNER_TEMP/top-during-tests.log" 2>&1 &
          top_pid=$!
          echo "$top_pid" >"$RUNNER_TEMP/top.pid"
          # Test timeouts reach both frameworks. A test ends at its own limit: XCTest's executionTimeAllowance, or
          # Swift Testing's .timeLimit, which the bundle reports as "exceeded execution time allowance". A test
          # with neither ends at the 120 s default; the 300 s maximum only caps longer limits. Whether a
          # parameterised test's allowance applies per case or per function is not known. A test that blocks its
          # thread past its limit is not reported: xcodebuild kills and relaunches the test runner, the relaunch
          # runs no further tests, and the test is missing from the bundle. So there is no -quiet: this log keeps
          # every test's start and end lines, and the report step fails on a test that started and never ended.
          status=0
          xcodebuild test-without-building -scheme PactSwift-Package -destination "id=$UDID" -resultBundlePath "$bundle" \
            -test-timeouts-enabled YES -default-test-execution-time-allowance 120 -maximum-test-execution-time-allowance 300 \
            SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES 2>&1 \
            | tee "$RUNNER_TEMP/xcodebuild-test.log" || status=$?
          kill "$top_pid" 2>/dev/null || true
          echo "::group::top during testing (every 10 s)"; cat "$RUNNER_TEMP/top-during-tests.log"; echo "::endgroup::"
          # The report step reads this; no file means this step was killed at its time limit.
          echo "$status" >"$RUNNER_TEMP/simulator-status"
          exit "$status"

