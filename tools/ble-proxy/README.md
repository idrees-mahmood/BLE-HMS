# macOS BLE proxy

This standalone Swift executable bridges TCP loopback messages to
CoreBluetooth for the HMS Offline site runner. The current supervisor launches
one proxy process per simulated phone, giving each phone its own
`CBCentralManager` and BLE connection; it does not use one multiplexed central
for all simulated phones.

## Prerequisites

- macOS 12 or later with Bluetooth enabled
- Swift 5.9 or later (included with current Xcode command-line tools)

## Build

```bash
cd tools/ble-proxy
swift build -c release
```

The `ble-proxy` executable is written to SwiftPM's release binary directory.
For the resolved path, run `swift build -c release --show-bin-path`.

## Run manually

Manual invocation is useful for protocol debugging; normal hardware runs use
`harness/run.sh`, which builds and launches proxies automatically.

```bash
"$(swift build -c release --show-bin-path)/ble-proxy" \
  --port-file=/tmp/hms-ble-proxy.port
```

The process writes its loopback TCP port to the requested file. IPC envelopes
are defined in `Sources/BLEProxy/Wire.swift` and mirrored by the Flutter proxy
client in `mobile-app/lib/features/sync/proxy_ipc_messages.dart`.

Return to the [HMS Offline README](../../README.md).
