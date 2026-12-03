          xcodebuild build-for-testing -scheme UserClient-Package -configuration Release -destination generic/platform=iOS \
            -derivedDataPath "$RUNNER_TEMP/client-device" \
            CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet
          for target in UserClientTests UsersProviderTests UsersRoundTripTests; do
            bundle="$(find "$RUNNER_TEMP/client-device/Build/Products" -path '*-iphoneos/*' -name "$target.xctest" | head -n 1)"
            if [ -z "$bundle" ]; then
              echo "error: the client package's device build made no $target bundle" >&2
              exit 1
            fi
          done
          # The client's own link of the verifier: the core's IOKit references exist only in its macOS slice.
          bundle="$(find "$RUNNER_TEMP/client-device/Build/Products" -path '*-iphoneos/*' -name UsersRoundTripTests.xctest | head -n 1)"
          libraries="$(otool -L "$bundle/UsersRoundTripTests")"
          if grep -q IOKit <<<"$libraries"; then
            echo "error: the client's round-trip tests link IOKit on iOS" >&2
            exit 1
          fi

