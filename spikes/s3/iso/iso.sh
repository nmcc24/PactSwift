#!/bin/bash
# usage: iso.sh <dir> ; compiles each caller shape × run variant × client setting
cd "$1"
gen() { # $1 fn, $2 args, $3 caller kind
cat <<EOF
import Foundation
import PactSwift
final class Counter { var n = 0 }  // not Sendable
let i = Interaction("x").withRequest(method: .get, path: "/x").willRespondWith(status: 200)
let p = Pact(consumer: "c", provider: "p", writer: PactFileWriter(mode: .merge), directory: URL(filePath: "/tmp"))
@MainActor var mainState = 0
EOF
case $3 in
main) cat <<EOF
@MainActor func caller() async throws {
  let c = Counter()
  try await p.$1($2) { _ in c.n += 1; mainState += 1 }
  print(c.n)
}
EOF
;;
actorCounter) cat <<EOF
actor A { var state = 0
  func caller() async throws { let c = Counter(); try await p.$1($2) { _ in c.n += 1 }; print(c.n) } }
EOF
;;
actorState) cat <<EOF
actor A { var state = 0
  func caller() async throws { try await p.$1($2) { _ in state += 1 } } }
EOF
;;
actorBoth) cat <<EOF
actor A { var state = 0
  func caller() async throws { let c = Counter(); try await p.$1($2) { _ in c.n += 1; state += 1 }; print(c.n) } }
EOF
;;
nonisolated) cat <<EOF
func caller() async throws { let c = Counter(); try await p.$1($2) { _ in c.n += 1 }; print(c.n) }
EOF
;;
esac
}
for pair in "run:i" "runNoIso:[i]" "runConcurrent:[i]"; do f=${pair%%:*}; a=${pair#*:}
  for kind in main actorCounter actorState actorBoth nonisolated; do
    for t in OnLib OffLib; do
      gen $f "$a" $kind > Sources/$t/Callers.swift
      swift build --target $t > /tmp/iso-$$.log 2>&1; rc=$?
      errs=$(sed 's/\x1b\[[0-9;]*m//g' /tmp/iso-$$.log | grep -E "^/.*(error|warning):" | sed 's/.*Callers.swift://; s/ \[#.*//' | sort -u | tr '\n' ';')
      echo "$f | $kind | $t | exit $rc | $errs"
    done
  done
done
