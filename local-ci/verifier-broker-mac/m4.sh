          bundle="$RUNNER_TEMP/simulator-tests.xcresult"
          if [ -f "$RUNNER_TEMP/simulator-status" ]; then
            status="$(cat "$RUNNER_TEMP/simulator-status")"
          else
            echo "::error::The simulator test step was stopped (time limit or cancellation); the tests below never finished."
            status=124
            # The killed step leaves top and xcodebuild running. SIGINT lets xcodebuild close the result bundle;
            # whatever is left after 60 s is killed (on the Mac it was still finalising the bundle at 30 s). tee then
            # exits, and the log is final. Killing xcodebuild by name
            # assumes a runner with one job: the hosted runner or the pactswift-vm VM, which runs one job and is deleted.
            # On a runner that shares its machine, pkill -x would end other jobs' processes: do not use it there.
            if [ -f "$RUNNER_TEMP/top.pid" ]; then kill "$(cat "$RUNNER_TEMP/top.pid")" 2>/dev/null || true; fi
            pkill -INT -x xcodebuild || true
            for _ in $(seq 60); do pgrep -x xcodebuild >/dev/null || break; sleep 1; done
            pkill -KILL -x xcodebuild || true
            for _ in 1 2 3 4 5; do pgrep -x tee >/dev/null || break; sleep 1; done
          fi
          # A test that blocks its thread past its limit is missing from the bundle and from xcodebuild's Failing
          # tests list. Its start line without an end line in xcodebuild's log names it. The names are printed
          # first, before xcresulttool, which may stall on a killed bundle.
          python3 -I Scripts/unfinished-tests --names "$RUNNER_TEMP/xcodebuild-test.log" || true
          if [ -d "$bundle" ]; then
            # A failure here leaves summary.json missing or partial; the report fails on that (it does not trust it).
            xcrun xcresulttool get test-results summary --path "$bundle" --format json >"$RUNNER_TEMP/summary.json" \
              || echo "::warning::xcresulttool could not read the result bundle's summary"
            xcrun xcresulttool export diagnostics --path "$bundle" \
              --output-path "$RUNNER_TEMP/simulator-diagnostics" || echo "::warning::could not export the bundle's diagnostics"
            xcrun xcresulttool get test-results tests --path "$bundle" --format json >"$RUNNER_TEMP/simulator-tests.json" \
              || echo "::warning::xcresulttool could not list the tests' durations"
          fi
          # Then the gate: a test with a start line and no end line fails this step, whatever xcodebuild's status was,
          # unless the bundle has the test (its end line was only not read, which is a warning). A test that is not
          # in the bundle, or a bundle that cannot be read, fails.
          unfinished=0
          python3 -I Scripts/unfinished-tests --fail --bundle-tests "$RUNNER_TEMP/simulator-tests.json" \
            "$RUNNER_TEMP/xcodebuild-test.log" || unfinished=$?
          # The report lists every failure from the bundle, xcodebuild's log and the test output (the bundle drops
          # results after a time-limit relaunch), prints the run's duration, and decides the step's status.
          report=0
          python3 -I Scripts/simulator-test-report --status "$status" --bundle "$bundle" \
            --summary "$RUNNER_TEMP/summary.json" --log "$RUNNER_TEMP/xcodebuild-test.log" \
            --diagnostics "$RUNNER_TEMP/simulator-diagnostics" \
            --launched-at "$(cat "$RUNNER_TEMP/simulator-launched-at")" --tests "$RUNNER_TEMP/simulator-tests.json" \
            --expect-target PactFFITests --expect-target PactSwiftTests --expect-target PactSwiftVerifierTests \
            || report=$?
          if [ "$report" -ne 0 ]; then exit "$report"; fi
          exit "$unfinished"

