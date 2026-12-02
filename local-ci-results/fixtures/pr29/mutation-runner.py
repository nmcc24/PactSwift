import subprocess, sys, time, re, os
W=os.environ['W']; OUT=sys.argv[1]
SRC='Sources/PactSwift/Deprecated/Pact+Completion.swift'
ART='Tests/PactSwiftTests/Consumer/AsyncRunTests.swift'
MST='Tests/PactSwiftTests/Consumer/MockServiceTests.swift'
M={
 '1':[(SRC,'_ = try? await Task.sleep(for: duration)\n','_ = try? await Task.sleep(for: duration * 20)\n')],
 '2':[(SRC,'_ = try? await Task.sleep(for: duration)\n','_ = try? await Task.sleep(for: .seconds(10))\n')],
 '3':[(SRC,'= { await Pact.completionSleep($0) },','= { _ = try? await Task.sleep(for: $0 * 20) },')],
 '4':[(SRC,'try await completionRun(interactions, timeout: timeout, isolation: isolation, testFunction: testFunction)','try await completionRun(interactions, timeout: timeout, isolation: isolation, timerSleep: { _ = try? await Task.sleep(for: $0 * 20) }, testFunction: testFunction)')],
 '5':[(SRC,'await timerSleep(.seconds(timeout))','_ = try? await Task.sleep(for: .seconds(timeout))')],
 '6':[(SRC,'await timerSleep(.seconds(timeout))','await timerSleep(.seconds(10))')],
 '7':[(SRC,'      defer {\n        timer.cancel()','      let realTimer = Task {\n        _ = try? await Task.sleep(for: .seconds(0.5))\n        continuation.yield(.timedOut)\n      }\n      defer {\n        realTimer.cancel()\n        timer.cancel()')],
 '8':[(SRC,'case nil: throw CancellationError()','case nil: throw CompletionTimeout(seconds: timeout)')],
 '9':[(SRC,'''      var outcome: CompletionSignal?
      for await signal in signals {
        outcome = signal
        break
      }''','''      let outcome: CompletionSignal? = await withCheckedContinuation { (resume: CheckedContinuation<CompletionSignal?, Never>) in
        Task {
          for await signal in signals {
            resume.resume(returning: signal)
            return
          }
        }
      }''')],
 '10':[(SRC,'        continuation.yield(.timedOut)\n      }\n      defer','        continuation.yield(.done)\n      }\n      defer')],
 '11':[(SRC,'timeout: TimeInterval = 10,','timeout: TimeInterval = 5,')],
 '12':[(ART,'try await Task.sleep(for: .seconds(120))','try await Task { try await Task.sleep(for: .seconds(120)) }.value')],
 '13a':[(MST,'let date = exampleFormatter(format, timeZone: .current).date(from: start)','let date = exampleFormatter(format, timeZone: .current).date(from: start)?.addingTimeInterval(-120)')],
 '13b':[(MST,'let date = exampleFormatter(format, timeZone: .current).date(from: start)','let date = exampleFormatter(format, timeZone: .current).date(from: start)?.addingTimeInterval(2)')],
}
FILT={'12':'AsyncRunTests/cancelledBodyThrowsAndWritesNothing','13a':'MockServiceTests/matchersInPOSTBodyAndDateTimeExpression','13b':'MockServiceTests/matchersInPOSTBodyAndDateTimeExpression'}
for k in sys.argv[2:]:
    subprocess.run(['git','checkout','-q','--','.'],cwd=W)
    ok=True
    for f,a,b in M[k]:
        p=os.path.join(W,f); s=open(p).read()
        if a not in s: print(f'{k}: PATTERN NOT FOUND in {f}: {a[:60]!r}'); ok=False; break
        s=s.replace(a,b) if k!='11' else s.replace(a,b)
        open(p,'w').write(s)
    if not ok: continue
    diff=subprocess.run(['git','diff','--stat'],cwd=W,capture_output=True,text=True).stdout.strip().split('\n')[-1]
    b=subprocess.run(['swift','build','--build-tests'],cwd=W,capture_output=True,text=True)
    if b.returncode: 
        open(f'{OUT}/m{k}.build.log','w').write(b.stdout+b.stderr); print(f'{k}: BUILD FAILED', [l for l in (b.stdout+b.stderr).split('\n') if 'error:' in l][:3]); continue
    t=time.time()
    r=subprocess.run(['timeout','600','swift','test','--skip-build','--filter',FILT.get(k,'CompletionRun')],cwd=W,capture_output=True,text=True)
    dt=time.time()-t
    log=r.stdout+r.stderr; open(f'{OUT}/m{k}.log','w').write(log)
    fails=sorted(set(re.findall(r'✘ Test (\S+?)\(?[^ ]*\)? (?:recorded an issue|failed)',log)))
    failed_tests=sorted(set(m for m in re.findall(r'(?:✘|􀢄) Test ([^\s(]+\([^)]*\)) failed',log)))
    xc=sorted(set(re.findall(r"Test Case '-\[\S+ (\w+)\]' failed",log)))
    limits=[l.strip()[:140] for l in log.split('\n') if 'Time limit was exceeded' in l]
    print(f'{k}: exit={r.returncode} {"TIMEOUT(600s)" if r.returncode==124 else ""} wall={dt:.1f}s diff=[{diff}]')
    print(f'    failed(Swift Testing): {failed_tests}')
    print(f'    failed(XCTest): {xc}')
    for l in limits[:3]: print('    limit:', l)
    for l in [l for l in log.split('\n') if re.search(r'Test run with|Executed \d+ tests', l)][-3:]: print('    ', l.strip()[:150])
subprocess.run(['git','checkout','-q','--','.'],cwd=W)
