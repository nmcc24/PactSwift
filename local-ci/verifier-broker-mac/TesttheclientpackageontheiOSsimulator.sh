          set -o pipefail
          bundle="$RUNNER_TEMP/client-simulator-tests.xcresult"
          rm -rf "$bundle" "$RUNNER_TEMP/client-simulator-diagnostics" "$RUNNER_TEMP/client-summary.json"
          (cd Tests/ClientPackage && xcodebuild build-for-testing -scheme UserClient-Package -destination "id=$UDID" \
            SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet)
          launched_at="$(date -u +%s)"
          status=0
          (cd Tests/ClientPackage && xcodebuild test-without-building -scheme UserClient-Package -destination "id=$UDID" \
            -resultBundlePath "$bundle" SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet) 2>&1 \
            | tee "$RUNNER_TEMP/client-xcodebuild-test.log" || status=$?
          if [ -d "$bundle" ]; then
            xcrun xcresulttool get test-results summary --path "$bundle" --format json >"$RUNNER_TEMP/client-summary.json" \
              || echo "::warning::xcresulttool could not read the result bundle's summary"
            xcrun xcresulttool export diagnostics --path "$bundle" \
              --output-path "$RUNNER_TEMP/client-simulator-diagnostics" || echo "::warning::could not export the bundle's diagnostics"
          fi
          python3 -I Scripts/simulator-test-report --status "$status" --bundle "$bundle" \
            --summary "$RUNNER_TEMP/client-summary.json" --log "$RUNNER_TEMP/client-xcodebuild-test.log" \
            --diagnostics "$RUNNER_TEMP/client-simulator-diagnostics" --launched-at "$launched_at" \
            --expect-target UserClientTests --expect-target UsersProviderTests --expect-target UsersRoundTripTests

