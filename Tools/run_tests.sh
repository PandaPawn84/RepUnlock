#!/bin/zsh
# Builds and runs the logic tests (rep counters + minute bank) on the Mac. No phone needed.
# Usage, from the project folder:  Tools/run_tests.sh
set -e
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/repunlock-tests"
xcrun swiftc -O Shared/BankState.swift Shared/HealthMinutes.swift Shared/Exercise.swift Shared/ProgressStats.swift Shared/Competition.swift RepUnlock/Exercises/*.swift Tests/main.swift -o "$OUT"
"$OUT"
