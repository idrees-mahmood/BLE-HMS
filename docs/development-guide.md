# Development Guide

## Prerequisites

| Tool | Version | Install |
|------|---------|---------|
| Flutter | 3.41.6 (stable; verified release toolchain) | https://docs.flutter.dev/get-started/install |
| Dart | 3.11.4 (bundled with Flutter 3.41.6) | Installed with Flutter |
| Xcode | 15+ | Mac App Store |
| Android Studio | Hedgehog+ | https://developer.android.com/studio |
| CocoaPods | 1.14+ | `sudo gem install cocoapods` |
| PlatformIO | 6.x | `pip install platformio` or VS Code extension |

```bash
flutter doctor -v
```

Executable Dart/Flutter packages commit `pubspec.lock` so dependency resolution
reuses the validated versions. The reusable `harness/shared` and
`harness/scenarios` library packages intentionally leave their lockfiles
uncommitted so they remain testable across compatible dependency versions.

---

## Mobile App Setup

```bash
cd mobile-app
flutter pub get
dart run build_runner build --delete-conflicting-outputs
```

The `build_runner` step generates Drift database code (`.g.dart`). Run it after any table or DAO change.

### Running on iPhone

1. Open `ios/Runner.xcworkspace` in Xcode
2. Set **Team** under Signing & Capabilities (free Apple ID works)
3. Set a unique **Bundle Identifier**
4. Under **Background Modes**, enable:
   - Uses Bluetooth LE accessories
   - Acts as a Bluetooth LE accessory
   - Background fetch / Background processing
5. Install pods: `cd ios && pod install && cd ..`
6. Connect iPhone via USB, trust the computer
7. `flutter run`

### Running on Android

1. Enable Developer Options (Settings > About > tap Build Number 7x)
2. Enable USB Debugging
3. Connect via USB, accept RSA key prompt
4. `flutter run`

---

## ESP32 Setup

```bash
cd embedded/ESP32-Mesh-Node

# Build relay firmware (single node)
~/.platformio/penv/bin/pio run -e relay

# Flash to ESP32
~/.platformio/penv/bin/pio run -e relay --target upload

# Serial monitor
~/.platformio/penv/bin/pio device monitor
```

For multi-hop mesh (requires 2+ ESP32 boards):

```bash
~/.platformio/penv/bin/pio run -e mesh --target upload
```

---

## Debug Logging

### Flutter app — filter by subsystem

```bash
flutter logs | grep HMS

# Specific subsystems
flutter logs | grep BLE          # BLE connection/discovery
flutter logs | grep SYNC         # SyncBloc state transitions
flutter logs | grep SYNC_ENGINE  # Sync protocol steps
flutter logs | grep LAMPORT      # Lamport clock tick/update
flutter logs | grep CONFLICT     # Conflict resolution decisions
flutter logs | grep BLOC         # BLoC CRUD events

# Save to file
flutter logs | grep HMS > debug_$(date +%Y%m%d_%H%M%S).log
```

### ESP32 — serial monitor tags

```bash
~/.platformio/penv/bin/pio device monitor | grep Router   # Message routing
~/.platformio/penv/bin/pio device monitor | grep BLE      # Connections
~/.platformio/penv/bin/pio device monitor | grep Queue    # Message queue
~/.platformio/penv/bin/pio device monitor | grep Status   # 30s status report
```

---

## Running Tests

### Unit + BLoC tests (fast, no hardware)

```bash
cd mobile-app
flutter test
```

This runs all 52 unit tests covering: repositories, conflict resolver, Lamport clock, message handler, patient BLoC, sync BLoC, onboarding cubit.

### Mesh simulation tests (no hardware)

```bash
# All simulation scenarios (A-E)
flutter test test/mesh/ --exclude-tags=slow

# Scale test (20 phones, 1000 patients — takes longer)
flutter test test/mesh/scenarios/scale_test.dart
```

### CLI test runner (structured output)

```bash
# Run all scenarios with structured report
dart run test/mesh_cli.dart

# Specific scenario
dart run test/mesh_cli.dart --scenario=convergence --phones=5
dart run test/mesh_cli.dart --scenario=conflict
dart run test/mesh_cli.dart --scenario=tombstone
dart run test/mesh_cli.dart --scenario=partition --phones=6
dart run test/mesh_cli.dart --scenario=lamport
dart run test/mesh_cli.dart --scenario=scale --phones=20

# With fault injection
dart run test/mesh_cli.dart --scenario=convergence --drop-rate=0.1

# JSON output for scripting
dart run test/mesh_cli.dart --format=json > results.json
```

### What the tests cover

| Scenario | What it tests | Phones | Pass criteria |
|----------|--------------|--------|---------------|
| A. Convergence | N phones create unique data, sync, all converge | 5 | All phones have identical data sets |
| B. Conflict | Two phones edit same record, LWW resolves | 2 | Higher Lamport timestamp wins |
| C. Tombstone | Delete vs edit — tombstone always wins | 2 | Deleted record gone on both phones |
| D. Partition | Network split, both groups create data, heal, reconverge | 6 | All data from both partitions on all phones |
| E. Lamport ordering | Messages arrive out of order | 2 | All records applied, clock advances correctly |
| F. Scale | 20 phones, 50 patients each | 20 | 1000 patients converged across all phones |
| G. Integrity | Post-condition on all scenarios | - | No missing, phantom, or duplicate records |

### Expected test output (convergence)

```
===============================================================
  HMS Mesh Test - Convergence (5 virtual phones + relay)
===============================================================

Phase 1: Seed data
  V-Phone-1  created 1 patient, 1 vital
  V-Phone-2  created 2 patients
  ...

Phase 3: Verify convergence
  +------------+----------+--------+---------+--------+
  | Device     | Patients | Vitals | Records | Match? |
  +------------+----------+--------+---------+--------+
  | V-Phone-1  |        7 |      2 |       0 | PASS   |
  | V-Phone-2  |        7 |      2 |       0 | PASS   |
  ...

  RESULT: PASS
  Duration: 351ms | Messages: 360 | Conflicts: 0
===============================================================
```

### Hardware-in-the-loop tests (virtual phones + real ESP32)

The hardware test harness is a separate Flutter macOS app at `hardware-test/`. Virtual phones on your Mac connect to a real ESP32 over your Mac's Bluetooth, so you can test the mesh protocol against real firmware without needing multiple physical phones. Kept as a sibling project so its `universal_ble` dependency never gets linked into the iOS production build.

```bash
cd hardware-test
flutter run -d macos
```

**Workflow:**
1. Power on the ESP32 (flashed with `relay` firmware)
2. Launch the harness — a Flutter window opens
3. Click "Scan for ESP32" — device appears in the list
4. Select the ESP32, pick number of virtual phones (1-5)
5. Click "Run Convergence" — virtual phones connect, exchange patients via ESP32 relay, verify convergence
6. Log pane shows all BLE traffic and the final pass/fail

**Mixed real + virtual:** If the HMS app is also running on your iPhone and connected to the same ESP32, the iPhone will receive patients created by virtual phones (and vice versa) — same protocol, same data flow.

### Hardware tests (all real devices)

See `embedded/ESP32-Mesh-Node/INTEGRATION_TESTS.md` for the full checklist. Summary:

1. Flash ESP32 with relay firmware
2. Open serial monitor
3. Install app on 2 phones
4. Both phones connect to ESP32 via Sync screen
5. Create patient on Phone A
6. Patient appears on Phone B within 10 seconds

---

## Troubleshooting

### iOS

| Issue | Fix |
|-------|-----|
| `Signing requires a development team` | Set Team in Xcode Signing & Capabilities |
| `No provisioning profile` | Use automatic signing with a free Apple ID |
| `CocoaPods could not find compatible versions` | `cd ios && pod repo update && pod install` |
| BLE scan returns no devices | Check Bluetooth + Location permissions in Settings |
| Background sync crash | Expected — see Known Issues below |

### Android

| Issue | Fix |
|-------|-----|
| `INSTALL_FAILED_USER_RESTRICTED` | Enable "Install via USB" in Developer Options |
| BLE scan returns nothing | Grant Location permission AND turn on device Location |
| Background sync never fires | Disable battery optimisation for the app |

### ESP32

| Issue | Fix |
|-------|-----|
| `No device found` on flash | Check USB cable (some are charge-only) |
| `Failed to connect to ESP32` | Hold BOOT button during flash |
| No serial output | Check `monitor_speed = 115200` |

---

## Known Issues

### iOS background sync is disabled

Background sync via `workmanager` is **Android-only**. On iOS, the plugin crashes with `NSInternalInconsistencyException: No launch handler registered for task`. The `workmanager` plugin requires native-side registration in `AppDelegate.swift` which is not configured.

**Workaround**: Sync works in the foreground via the Sync screen on all platforms.

**To fix**: Follow the [workmanager iOS setup guide](https://github.com/fluttercommunity/flutter_workmanager/blob/main/IOS_SETUP.md).

### iOS BLE reads return garbage on first attempt

The ESP32's device info characteristic sometimes returns cached/partial bytes on iOS. A retry loop with 500ms delay is in place, with a fallback assumption of ESP32 relay type.

---

## Common Tasks

### Regenerate database code

```bash
dart run build_runner build --delete-conflicting-outputs
```

### Add a new Drift table

1. Create table file in `lib/data/database/tables/`
2. Create DAO in `lib/data/database/daos/`
3. Add both to `@DriftDatabase` in `app_database.dart`
4. Run `build_runner`
5. Increment `schemaVersion` and add migration if needed

### Run a single test

```bash
flutter test test/services/conflict_resolver_test.dart -v
```

---

## Always-on Mesh Sync (post-2026-04-26)

The app no longer has a manual "Bluetooth on / pick a device / Sync"
flow. Instead:

1. **App launch:** preflight runs → if perms+adapter OK, `TetherSession`
   starts scanning. Status pill in the app bar shows `Searching…`.
2. **First ESP32 found:** auto-connect. Pill turns green with the node
   short-id. An immediate sync fires to drain the ESP32's queue + push
   any locally accumulated rows.
3. **While tethered:**
   - Local writes trigger a **debounced 3 s flush** via
     `AutoSyncScheduler.start()` watching Drift's all-tables stream.
   - A **120 s periodic safety-net** sync runs regardless of activity.
   - **RSSI roaming** swaps to a stronger node if seen at +10 dBm for 2
     consecutive sightings.
4. **On disconnect:** exponential backoff 1-2-4-8-16 s, then fall back
   to a fresh scan. Pill goes amber; banner reads "Working offline —
   patient data not syncing".
5. **Inbound writes** from other phones surface as toasts attributed by
   staff name ("Updated by Dr. Hussein") with a "View" action that opens
   the field-level diff sheet. The same diffs are persisted into
   `sync_logs.metadata` so the sync history view can replay them later.

### Watching tether logs

```bash
flutter logs | grep -E "TETHER|AUTO_SYNC|SYNC_ENGINE|CONFLICT"
```

Useful subsystems:
- `[TETHER] → <state>` — state machine transitions
- `[TETHER] roam: ...` — roaming candidate evaluation
- `[AUTO_SYNC] flushing to ...` — outbound flush triggers
- `[SYNC_ENGINE] performSync(...)` — sync round entry
- `[SYNC_BLOC] ack from ... highestLamport=N` — ACK watermark advance

### Manual sync

The "Sync now" button on the sync screen still works as a manual
override (e.g., for testing). It calls `SyncBloc.add(SyncPerformSyncEvent)`
directly against the currently tethered peer.

### Schema notes

Early schema migrations were additive:
- v1 → v2 added `device_metadata.last_acked_lamport_per_peer`
- v2 → v3 added `sync_logs.metadata`

Both are additive nullable / default-empty migrations; you do **not**
need to wipe app data when pulling these changes.
