# RepUnlock

Earn screen time with exercise. Reps (counted by the camera) earn minutes on **each** blocked app.

## Status

**Phase 1 (done, tested on a phone):** camera rep counting, the minute bank, daily cap, emergency unlock, streak, setup guides.
Push-ups are tuned with real workouts. Pull-ups, squats and jumping jacks are tested with made-up poses only so far.

**Phase 2 (built, installed, not yet tested on the phone):**
- Screen Time access, and choosing apps, categories or websites to block
- Blocking apps that are out of minutes; unblocking when you earn more
- Tracking each app's use minute by minute, even when RepUnlock is closed
- Custom block screen
- Emergency unlock that really unlocks everything for 5 minutes, then re-locks
- Midnight reset that re-locks everything
- Deterrents: turning off Screen Time access breaks the day's streak, and an optional
  "Prevent deleting apps" switch (turning it off waits until tomorrow)

**Phase 3 (on TestFlight):** steps and runs from Apple Health, automatic exercise detection, and a
weekly friends leaderboard through iCloud. The leaderboard's database layout is `Config/CloudKitSchema.ckdb`.

Building it yourself needs your own paid Apple developer team, app IDs, App Group and iCloud container.
Shipping through TestFlight or the App Store also needs Apple's Family Controls approval.

## Exercises

| Exercise | Earns | Camera |
|---|---|---|
| Push-ups | 1 min per rep | Phone sideways on the floor, to your side |
| Pull-ups | 1 min per rep | Phone upright, in front of the bar |
| Squats | 1 min per 2 reps | Phone upright, facing you or to your side |
| Jumping jacks | 1 min per 4 reps | Phone upright, facing you |

## How the rules work

- Reps earn minutes for every blocked app (10 push-ups with 3 apps = 10 minutes on each).
- Minutes only run down while you're in that app.
- Daily cap per app. Lowering it is immediate. Raising it takes effect tomorrow.
- Everything resets at midnight. Unused minutes are lost.
- Emergency unlock: once a day, everything opens for 5 minutes. Tomorrow's first 5 minutes of reps pay it back, and unpaid debt carries forward.
- Adding an app blocks it right away. Removing one takes effect tomorrow.

## Where to tweak things

| What | File |
|---|---|
| Minutes per rep, exercise names | `Shared/Exercise.swift` |
| How strict each exercise is | `Thresholds` in `RepUnlock/Exercises/<Exercise>Counter.swift` |
| Emergency length, cap limits | `BankRules` in `Shared/BankState.swift` |
| Block screen text and colors | `RepUnlockShield/ShieldConfigurationExtension.swift` |
| Setup instructions | `RepUnlock/Views/PlacementGuideView.swift` |
| App icon | `Tools/make_icon.swift` |

## Code layout

- `RepUnlock/`: the app (screens, camera, rep counters)
- `Shared/`: used by the app and the extensions: minute bank rules, shared storage, blocking
- `RepUnlockMonitor/`: runs in the background, records app usage, re-locks apps, midnight reset
- `RepUnlockShield/`: draws the block screen
- `RepUnlockShieldAction/`: handles the block screen's button
- `Config/`: permissions (entitlements) and extension settings
- `Tests/`, `Tools/run_tests.sh`: logic tests (`Tools/run_tests.sh` from this folder)
- `Tools/replay.sh <log.jsonl>`: replays a workout log from the phone through the rep counters

## Building and installing

Open `RepUnlock.xcodeproj` and press Run with the iPhone selected, or ask Claude to do it.
