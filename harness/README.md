# HMS Offline evaluation harness

The harness coordinates repeatable sync scenarios across simulated or
hardware-connected sites. Its packages are deliberately split by runtime:

- `shared/` — event, clock, state, and wire types used across the harness.
- `scenarios/` — scenario DSL, actions, assertions, and runtime contracts.
- `director/` — HTTP/WebSocket coordinator, dashboard, and per-run SQLite
  event storage.
- `headless_runner/` — pure-Dart simulated site for exercising the director
  protocol without Flutter or BLE.
- `site_runner/` — Flutter macOS supervisor for simulated phones using real BLE
  hardware. It launches one Swift BLE proxy process per simulated phone.

## Prerequisites

- The verified release toolchain is Flutter 3.41.6 with its bundled Dart
  3.11.4.
- macOS Bluetooth and the Swift proxy for physical BLE runs

The executable packages (`director`, `headless_runner`, and `site_runner`)
commit `pubspec.lock` for reproducible dependency resolution. The reusable
`shared` and `scenarios` library packages intentionally leave their lockfiles
uncommitted.

## Validate the pure-Dart packages

```bash
(cd harness/shared && dart pub get && dart test)
(cd harness/scenarios && dart pub get && dart test)
(cd harness/director && dart pub get && dart test)
```

## Run the director

From `harness/director`:

> **Security:** the director listens on `0.0.0.0`. Run it only on a trusted
> private network behind a firewall, and never expose its port to the public
> internet. Every site runner and other client must use the same generated
> `HOME_PC_TOKEN`.

```bash
dart pub get
export HOME_PC_TOKEN="$(openssl rand -hex 32)"
dart run bin/director.dart serve --port 8080 \
  --db-dir ./events --scenarios-dir ../scenarios/example
```

The dashboard is served on `http://localhost:8080/dashboard`; the management
API uses the same host and port.
WebSocket clients must register with the same token as their first message.

## Run a macOS hardware site

With the director already running, return to the repository root:

```bash
bash harness/run.sh
```

The script builds the Swift proxy when needed and starts `site_runner` on
macOS. Configuration and scenario execution are described in
[`runs/README.md`](runs/README.md) and [`scenarios/README.md`](scenarios/README.md).

Return to the [HMS Offline README](../README.md).
