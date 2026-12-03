#!/bin/bash
# Job-started hook of the pactswift-vm runner (D8). Install as /usr/local/libexec/vm-runner-job-guard.sh, next to
# /usr/local/libexec/vm-runner-job-guard. A hook that exits non-zero only FAILS the job: the runner still runs every
# later step whose condition is always() (and actions' pre: steps). So a refusal never returns: it kills the
# Runner.Worker that would run those steps, then halts this throwaway VM (Tartelet deletes the clone).
if /usr/bin/python3 -I /usr/local/libexec/vm-runner-job-guard; then
  exit 0
fi
echo "::error::vm-runner-job-guard: stopping the job and halting the VM"
# Walk up from this process to the Runner.Worker (normally the parent; an invoker may sit in between). No delay
# before the kill, ever: while the Worker lives, a cancel or a timeout lets it kill this hook and run always() steps.
killed=no
pid="$PPID"
while [[ -n "$pid" && "$pid" -gt 1 ]]; do
  if /bin/ps -o command= -p "$pid" | /usr/bin/grep -q 'Runner\.Worker'; then
    kill -KILL "$pid" || true
    killed=yes
    break
  fi
  pid="$(/bin/ps -o ppid= -p "$pid" | /usr/bin/tr -d ' ')" || break
done
# macOS pkill takes the signal first and rejects any option before it. -a: macOS pkill otherwise leaves out its own
# ancestors, which the Worker is. The Listener is left alone: it reports the dead Worker's job as failed.
/usr/bin/pkill -KILL -a -f 'Runner\.Worker' || true
if [[ "$killed" == no ]]; then echo "::error::vm-runner-job-guard: no Runner.Worker found among the ancestors"; fi
# Wait only when a Worker was killed (so the runner can report the failure); otherwise halt at once.
if [[ "$killed" == yes ]]; then /bin/sleep 5; fi
/usr/bin/sudo -n /sbin/halt -q || /usr/bin/sudo -n /sbin/shutdown -h now || true
/bin/sleep 86400
exit 1
