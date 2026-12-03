          xcodebuild build-for-testing -scheme PactSwift-Package -destination generic/platform=iOS \
            -derivedDataPath "$RUNNER_TEMP/device" \
            SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
          bundle="$(find "$RUNNER_TEMP/device/Build/Products" -path '*-iphoneos/*' -name PactSwiftVerifierTests.xctest | head -n 1)"
          test -n "$bundle"
          libraries="$(otool -L "$bundle/PactSwiftVerifierTests")"
          if grep -q IOKit <<<"$libraries"; then
            echo "error: the verifier tests link IOKit on iOS" >&2
            exit 1
          fi

