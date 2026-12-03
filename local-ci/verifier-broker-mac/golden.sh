          status=0
          for platform in macos ios; do
            echo "::group::pact-diff on $platform"
            PYTHONDONTWRITEBYTECODE=1 python3 -I Scripts/pact-diff --suggest \
              Tests/Fixtures/golden-1x "$RUNNER_TEMP/golden-2x-$platform" Tests/Fixtures/expected-diffs.json || status=1
            echo "::endgroup::"
          done
          exit "$status"

