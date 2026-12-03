# The two client steps of build.yml at the PR head, verbatim apart from the variables. Run from the repository root.
device_step() {
(cd Tests/ClientPackage
          xcodebuild build-for-testing -scheme UserClient -configuration Release -destination generic/platform=iOS \
            -derivedDataPath "$RUNNER_TEMP/client-device" \
            CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
          for target in UserClientTests UsersProviderTests UsersRoundTripTests; do
            bundle="$(find "$RUNNER_TEMP/client-device/Build/Products" -path '*-iphoneos/*' -name "$target.xctest" | head -n 1)"
            if [ -z "$bundle" ]; then
              echo "error: the client package's device build made no $target bundle" >&2
              exit 1
            fi
          done
          bundle="$(find "$RUNNER_TEMP/client-device/Build/Products" -path '*-iphoneos/*' -name UsersRoundTripTests.xctest | head -n 1)"
          libraries="$(otool -L "$bundle/UsersRoundTripTests")"
          if grep -q IOKit <<<"$libraries"; then
            echo "error: the client's round-trip tests link IOKit on iOS" >&2
            exit 1
          fi
)
}
sim_step() {
          set -o pipefail
          bundle="$RUNNER_TEMP/client-simulator-tests.xcresult"
          rm -rf "$bundle" "$RUNNER_TEMP/client-simulator-diagnostics" "$RUNNER_TEMP/client-summary.json"
          (cd Tests/ClientPackage && xcodebuild build-for-testing -scheme UserClient -destination "id=$UDID" \
            SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet $EXTRA) || return $?
          launched_at="$(date -u +%s)"
          status=0
          (cd Tests/ClientPackage && xcodebuild test-without-building -scheme UserClient -destination "id=$UDID" \
            -resultBundlePath "$bundle" SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet $EXTRA) 2>&1 \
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
}
