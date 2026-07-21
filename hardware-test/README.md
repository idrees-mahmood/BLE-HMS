# macOS hardware smoke utility

This Flutter macOS app runs virtual HMS phones through the production sync
engine while using the Mac's physical Bluetooth radio to communicate with a
real ESP32 relay. It is a focused, interactive smoke utility for scanning,
convergence, and add/edit traffic; it is separate from the mobile app so its
`universal_ble` dependency is not shipped on iOS.

## Prerequisites

- macOS with Bluetooth enabled
- Flutter 3.x and Xcode command-line tools
- A powered ESP32 built and flashed from
  [`embedded/ESP32-Mesh-Node`](../embedded/ESP32-Mesh-Node/)

## Build and run

Flash the relay firmware:

```bash
cd embedded/ESP32-Mesh-Node
pio run -e mesh --target upload
```

Then, from the repository root, launch the macOS utility:

```bash
cd hardware-test
flutter pub get
flutter build macos
flutter run -d macos
```

In the app, select **Scan for ESP32**, choose the relay and virtual-phone count,
then run **Run Convergence** or **Add + Edit Fuzz**. The checks use a real BLE
link, but their outcome applies only to the connected hardware and test load.

Return to the [HMS Offline README](../README.md).
