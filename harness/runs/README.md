# Test-harness field deployment runbook

This runbook covers a single end-to-end run on real hardware: home
PC + 1-3 laptops + 1-3 ESP32 mesh nodes + (optional) phones. It
applies to all three Phase 7 example scenarios
(`harness/scenarios/example/01-baseline-convergence.dart`,
`02-partition-heal.dart`, `03-three-site-chain.dart`).

If you have not yet run a scenario in the in-simulator harness, do
that first: `cd harness/scenarios && dart test test/example`.

---

## Prerequisites

- Home PC: macOS or Linux with Dart SDK ≥ 3.0, `sqlite3` available,
  network reachable from each site laptop (mDNS or static address).
- Site laptops (A, B, C): macOS preferred (the BLE adapter has the
  most coverage there), Flutter SDK matched to `mobile-app/`'s
  `flutter --version`, `dart` on PATH.
- ESP32 hardware: one mesh node per site. Firmware built in
  `embedded/ESP32-Mesh-Node/` and flashed via PlatformIO.
- Optional: real phones paired to one or more sites.

---

## Step 1 — Flash ESP32 firmware

On a workstation with PlatformIO installed:

```sh
cd embedded/ESP32-Mesh-Node
pio run --target upload --upload-port /dev/cu.usbserial-XXXX
```

Repeat for each ESP32, recording the BLE address (printed on the
serial console at boot — `BLE addr: ...`). For Phase 7 you need:

- Scenario 01 / 02: 2 ESP32s.
- Scenario 03: 3 ESP32s arranged in a chain (A within range of B,
  B within range of C, A NOT within range of C — verify with
  `nrfconnect`).

---

## Step 2 — Configure each laptop

On each site laptop:

```sh
mkdir -p ~/.fyp-harness
cp /path/to/repo/harness/runs/config.example/site-A.yaml \
   ~/.fyp-harness/site.yaml
$EDITOR ~/.fyp-harness/site.yaml
```

Edit the YAML to set:

- `site:` — single uppercase letter (A, B, or C).
- `home_pc.url:` — the home PC's reachable URL
  (e.g. `ws://192.168.1.42:8080/ws`).
- Optional `attached_phones:` if a real phone joins this site.

Then export the bearer token and ESP32 device id in the shell that
will launch the site_runner:

```sh
export HOME_PC_TOKEN='<same token as on home PC>'
export ESP32_DEVICE_ID='<BLE address of this site's ESP32>'
```

`HOME_PC_TOKEN` is read by `SiteConfig._interpolateEnv` and fails
loudly if unset; `ESP32_DEVICE_ID` is consumed by the Flutter app
via dart-define.

---

## Step 3 — Start the home-PC director

On the home PC:

```sh
cd harness/director
dart run bin/director.dart serve --port 8080 \
  --token $HOME_PC_TOKEN \
  --db-dir ./events
```

Leave this terminal open — the director streams ingest logs and
must stay running for the whole test. The `events/` directory will
fill with one SQLite database per `test_id`.

---

## Step 4 — Start each site laptop

On every site laptop, in two terminals:

Terminal 1 — site_runner (forwards events to the director):

```sh
cd harness/site_runner
dart run bin/site_runner.dart
```

Terminal 2 — Flutter app (the actual mesh participant):

```sh
cd mobile-app
flutter run -d macos --dart-define=ESP32_DEVICE_ID=$ESP32_DEVICE_ID
```

Wait for both to print `connected to home_pc` (or equivalent) before
proceeding.

---

## Step 5 — Prepare, begin, end (from the home PC)

Open a third home-PC terminal:

```sh
# Pick a memorable test_id — it becomes the SQLite filename and the
# report header. Convention: <scenario>-<YYYYMMDD>-<run#>.
TEST_ID=baseline-convergence-20260510-01

# Generate the YAML-compatible metadata sidecar from the Dart scenario.
(cd ../scenarios && dart run example/01-baseline-convergence.dart \
  --metadata-only > /tmp/01-baseline-convergence.scenario.yaml)

# Prepare the run from that sidecar. The CLI accepts metadata YAML, not Dart.
dart run bin/director.dart prepare \
  --test-id $TEST_ID \
  --token $HOME_PC_TOKEN \
  --scenario /tmp/01-baseline-convergence.scenario.yaml

# For another scenario, replace 01-baseline-convergence in both the Dart
# source and sidecar filename above before running prepare.

# Tell every site to start the timeline. This is the moment T+0.
dart run bin/director.dart begin \
  --test-id $TEST_ID \
  --token $HOME_PC_TOKEN

# Watch the serve terminal — events should be streaming. Wait until
# the scenario's wait-for-convergence step has completed (scenario 01
# = 30s, 02 = 95s, 03 = 60s — see
# harness/scenarios/example/README.md).

# Stop ingest and close out the per-test DB.
dart run bin/director.dart end \
  --test-id $TEST_ID \
  --token $HOME_PC_TOKEN
```

---

## Step 6 — Generate the report

Still on the home PC:

```sh
dart run bin/director.dart report \
  --test-id $TEST_ID \
  --db-dir ./events \
  --out report-$TEST_ID.md
```

Open `report-$TEST_ID.md` — it contains the assertion outcomes, the
per-table convergence summary, the bandwidth and digest-round
counts, and a one-line PASS/FAIL header. Capture this file as a
reproducibility artefact (see
`docs/evaluation-runbook.md`).

---

## Troubleshooting

### BLE GATT_ERROR 133

Toggle the host laptop's Bluetooth off and on, then `flutter run`
again. This is a documented Apple BLE-stack quirk; nothing on our
side reproduces or fixes it deterministically.

### WebSocket connection drops mid-run

The director's per-laptop event buffer absorbs short outages. As
long as the laptop reconnects before `end` fires, no operator
action is needed; events flush on reconnect. If the laptop stays
offline, that site's events for the gap window will be missing
from the report — note this alongside the captured run artefacts.

### Time skew across sites

The `EndToEndLatencyP99` and `NoLamportRegressions` primitives
tolerate small wall-clock skew, but extreme skew (> ~5s) starts to
distort the latency distribution. Verify NTP on each laptop:

```sh
sntp -d pool.ntp.org
```

If the offset is large, run `sudo sntp -sS pool.ntp.org` to force
a sync before starting the run.

### `ESP32_DEVICE_ID` env var not set

The Flutter app fails fast at startup with a clear message. Set
the env var (Step 2) and relaunch.

### `HOME_PC_TOKEN` referenced in YAML but not set

`SiteConfig.parseYaml` throws an `ArgumentError` referencing the
variable name. Same fix: export the env var and relaunch.
