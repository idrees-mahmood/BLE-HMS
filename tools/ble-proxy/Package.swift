// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ble-proxy",
    platforms: [.macOS(.v12)],
    // products: rename the executable from the target's PascalCase
    // "BLEProxy" (Swift convention for type-shaped target names) to
    // the kebab-case "ble-proxy" that run.sh + BleProxySpawner look
    // for. Without this, swift build produces .build/release/BLEProxy
    // and the lookup at .build/release/ble-proxy fails.
    products: [
        .executable(name: "ble-proxy", targets: ["BLEProxy"]),
    ],
    targets: [
        .executableTarget(
            name: "BLEProxy",
            path: "Sources/BLEProxy"
        ),
    ]
)
