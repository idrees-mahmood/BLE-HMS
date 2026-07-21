import 'dart:async';
import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

enum BlePreflightStatus {
  ready,
  permissionDenied,
  permissionPermanentlyDenied,
  bluetoothOff,
  locationOff,
  unauthorized,
  unsupported,
}

class BlePreflightResult {
  final BlePreflightStatus status;
  final String message;

  const BlePreflightResult(this.status, this.message);

  bool get isReady => status == BlePreflightStatus.ready;
}

/// Runs the sequence of checks BLE scanning needs before it can succeed:
/// runtime permissions, Bluetooth adapter on, (Android 11 and below)
/// location services on. Returns the first blocker found, or `ready`.
class BlePreflight {
  final FlutterReactiveBle _ble;

  BlePreflight([FlutterReactiveBle? ble]) : _ble = ble ?? FlutterReactiveBle();

  Future<BlePreflightResult> check() async {
    // Only Android and iOS gate on these — desktop builds short-circuit.
    if (!Platform.isAndroid && !Platform.isIOS) {
      return const BlePreflightResult(BlePreflightStatus.ready, '');
    }

    final permResult = await _checkPermissions();
    if (permResult != null) return permResult;

    // Sample current status, or wait briefly for the first event.
    var status = _ble.status;
    if (status == BleStatus.unknown) {
      status = await _ble.statusStream
          .firstWhere((s) => s != BleStatus.unknown)
          .timeout(
            const Duration(seconds: 2),
            onTimeout: () => BleStatus.unknown,
          );
    }

    debugPrint('[BLE] preflight status=$status');

    switch (status) {
      case BleStatus.ready:
        return const BlePreflightResult(BlePreflightStatus.ready, '');
      case BleStatus.poweredOff:
        return const BlePreflightResult(
          BlePreflightStatus.bluetoothOff,
          'Bluetooth is turned off. Turn it on to scan for nearby nodes.',
        );
      case BleStatus.locationServicesDisabled:
        return const BlePreflightResult(
          BlePreflightStatus.locationOff,
          'Location services are off. Android needs location enabled to '
          'discover Bluetooth devices.',
        );
      case BleStatus.unauthorized:
        return const BlePreflightResult(
          BlePreflightStatus.unauthorized,
          'Bluetooth access was denied. Grant the Nearby Devices permission '
          'in system settings.',
        );
      case BleStatus.unsupported:
        return const BlePreflightResult(
          BlePreflightStatus.unsupported,
          'This device does not support Bluetooth Low Energy.',
        );
      case BleStatus.unknown:
        // Treat unknown as not-ready with a generic message so the user
        // can retry; usually clears once the native BLE stack initialises.
        return const BlePreflightResult(
          BlePreflightStatus.unauthorized,
          'Bluetooth state is not yet available. Try again in a moment.',
        );
    }
  }

  Future<BlePreflightResult?> _checkPermissions() async {
    // iOS has no separate runtime permission for BLE central-mode scanning
    // — the system prompt is handled by CBCentralManager when
    // flutter_reactive_ble initializes. permission_handler's
    // `Permission.bluetooth` is the legacy peripheral-mode check and
    // reports `denied` even when the user has granted the OS prompt.
    // We rely on FlutterReactiveBle.status for iOS instead.
    if (!Platform.isAndroid) return null;

    final needed = <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      // ACCESS_FINE_LOCATION is required for BLE scanning on Android 11
      // and below. On 12+ it's not strictly needed (we set
      // neverForLocation in the manifest), but requesting it is harmless
      // — the OS auto-grants on newer versions.
      Permission.locationWhenInUse,
    ];

    final statuses = await needed.request();

    final permanentlyDenied = statuses.values
        .any((s) => s == PermissionStatus.permanentlyDenied);
    if (permanentlyDenied) {
      return const BlePreflightResult(
        BlePreflightStatus.permissionPermanentlyDenied,
        'Bluetooth permissions were permanently denied. Enable them in '
        'app settings to continue.',
      );
    }

    final denied = statuses.values.any((s) => !s.isGranted);
    if (denied) {
      return const BlePreflightResult(
        BlePreflightStatus.permissionDenied,
        'Bluetooth and location permissions are required to scan for '
        'nearby nodes.',
      );
    }
    return null;
  }
}

/// Opens the most relevant system settings screen for the given failure.
Future<void> openSettingsFor(BlePreflightStatus status) async {
  switch (status) {
    case BlePreflightStatus.permissionDenied:
    case BlePreflightStatus.permissionPermanentlyDenied:
    case BlePreflightStatus.unauthorized:
      await openAppSettings();
    case BlePreflightStatus.bluetoothOff:
      await AppSettings.openAppSettings(type: AppSettingsType.bluetooth);
    case BlePreflightStatus.locationOff:
      await AppSettings.openAppSettings(type: AppSettingsType.location);
    case BlePreflightStatus.unsupported:
    case BlePreflightStatus.ready:
      break;
  }
}
