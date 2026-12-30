#!/bin/zsh
# Replays a workout log through the rep counters. See Tools/Replay/main.swift.
set -e
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/repunlock-replay"
xcrun swiftc -O Shared/BankState.swift Shared/HealthMinutes.swift Shared/Exercise.swift Shared/ProgressStats.swift RepUnlock/Exercises/*.swift Tools/Replay/main.swift -o "$OUT"
cd - >/dev/null
"$OUT" "$@"
