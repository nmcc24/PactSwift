          set -o pipefail
          for configuration in debug release; do
            log="$RUNNER_TEMP/client-test-$configuration.log"
            echo "::group::client package, $configuration"
            swift test --package-path Tests/ClientPackage -c "$configuration" --disable-testable-imports \
              -Xswiftc -warnings-as-errors 2>&1 | tee "$log"
            echo "::endgroup::"
            # swift test exits 0 when no test ran: require a passing run and no failed one.
            if ! grep -Eq 'Test run with [1-9][0-9]* tests? .*passed' "$log" || grep -Eq 'Test run with .*failed' "$log"; then
              echo "error: the client package's tests did not all run and pass in $configuration" >&2
              exit 1
            fi
          done

