#!/bin/bash
# Usage: ios-run.sh <udid> <label>  (run from the PactSwift checkout; mirrors build.yml's apple job)
set -uo pipefail
UDID="$1"; L="$2"; OUT="$(cd ../mac-logs && pwd)/ios-$L"; rm -rf "$OUT"; mkdir -p "$OUT"
xcrun simctl boot "$UDID" 2>&1 || true
xcodebuild -list > "$OUT/schemes.txt" 2>&1
xcodebuild build-for-testing -scheme PactSwift-Package -destination "id=$UDID" -derivedDataPath "$OUT/dd" \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet > "$OUT/build-for-testing.log" 2>&1
echo "build-for-testing rc=$?"
xcrun simctl bootstatus "$UDID" -b > /dev/null
bundle="$OUT/simulator-tests.xcresult"; launched_at="$(date -u +%s)"; status=0
TEST_RUNNER_PACTSWIFT_GOLDEN_OUTPUT="$OUT/golden" xcodebuild test-without-building -scheme PactSwift-Package \
  -destination "id=$UDID" -derivedDataPath "$OUT/dd" -resultBundlePath "$bundle" \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES -quiet > "$OUT/xcodebuild-test.log" 2>&1 || status=$?
echo "test-without-building rc=$status"
xcrun xcresulttool get test-results summary --path "$bundle" --format json > "$OUT/summary.json" || echo "summary failed"
xcrun xcresulttool export diagnostics --path "$bundle" --output-path "$OUT/diagnostics" > /dev/null 2>&1 || echo "diagnostics failed"
python3 -I Scripts/simulator-test-report --status "$status" --bundle "$bundle" --summary "$OUT/summary.json" \
  --log "$OUT/xcodebuild-test.log" --diagnostics "$OUT/diagnostics" --launched-at "$launched_at" \
  --expect-target PactFFITests --expect-target PactSwiftTests --expect-target PactSwiftVerifierTests > "$OUT/report.txt" 2>&1
echo "simulator-test-report rc=$?"
