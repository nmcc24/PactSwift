#!/usr/bin/env bash
# Each-commit check: the macOS lines of section 8, then the client simulator and device steps of this commit's
# build.yml when it has them. Run from the repository root.
set -euo pipefail
R=$TMP
echo "=== $(git log -1 --format='%h %s')"
Scripts/check-upcoming-features >/dev/null && Scripts/check-unsafe >/dev/null && Scripts/check-compile-failures >/dev/null
swift build --build-tests > "$R/each.build.log" 2>&1
if grep -n 'warning:' "$R/each.build.log"; then echo "FAIL: warnings"; exit 1; fi
for c in debug release; do
  swift test --package-path Tests/ClientPackage -c "$c" --disable-testable-imports -Xswiftc -warnings-as-errors > "$R/each.client-$c.log" 2>&1
  grep -Eq 'Test run with [1-9][0-9]* tests? .*passed' "$R/each.client-$c.log" || { echo "FAIL: no passing run ($c)"; exit 1; }
  if grep -E 'Test run with .*failed' "$R/each.client-$c.log"; then echo "FAIL: failed tests ($c)"; exit 1; fi
  echo "client $c: $(grep -E 'Suite \w+ passed' "$R/each.client-$c.log" | awk '{print $3}' | tr '\n' ' ')"
done
for step in "📲 Build the client package for an iOS device" "🧪 Test the client package on the iOS simulator"; do
  if block="$(python3 -I "$R/run-step.py" .github/workflows/build.yml "$step" 2>/dev/null)"; then
    rm -rf "$RUNNER_TEMP/client-device"
    if [[ "$step" == *device* ]]; then
      (cd Tests/ClientPackage && bash -eo pipefail -c "$block") > "$R/each.device.log" 2>&1
      echo "device step ok: $(find "$RUNNER_TEMP/client-device/Build/Products" -name '*.xctest' 2>/dev/null | sed 's#.*/##' | sort | tr '\n' ' ')"
    else
      bash -eo pipefail -c "$block" > "$R/each.sim.log" 2>&1
      echo "sim step ok: $(grep -E 'Expected test targets|Simulator tests' "$R/each.sim.log" | tr '\n' ' ')"
    fi
  else
    echo "no step: $step"
  fi
done
