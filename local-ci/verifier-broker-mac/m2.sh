          start=$(date -u +%s)
          xcrun simctl bootstatus "$UDID" -b
          echo "bootstatus returned after $(( $(date -u +%s) - start )) s"; uptime
          # The first sample of top has no previous one to compare with, so its %CPU is meaningless: keep the second.
          echo "::group::top before testing"; top -l 2 -o cpu -n 12 | awk '/^Processes:/ { sample++ } sample >= 2'; echo "::endgroup::"

