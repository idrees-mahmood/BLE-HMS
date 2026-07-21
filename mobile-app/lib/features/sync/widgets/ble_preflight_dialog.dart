import 'package:flutter/material.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';

/// Shows a dialog describing why BLE scanning can't start, with an
/// action button that deep-links to the relevant system settings screen.
///
/// Returns `true` if the user tapped the primary action (indicating we
/// should retry the preflight once they return), `false` otherwise.
Future<bool> showBlePreflightDialog(
  BuildContext context,
  BlePreflightResult result,
) async {
  final (title, actionLabel) = _labelsFor(result.status);

  final retry = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(result.message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        if (actionLabel != null)
          FilledButton(
            onPressed: () async {
              await openSettingsFor(result.status);
              if (ctx.mounted) Navigator.of(ctx).pop(true);
            },
            child: Text(actionLabel),
          ),
      ],
    ),
  );
  return retry ?? false;
}

(String, String?) _labelsFor(BlePreflightStatus status) {
  switch (status) {
    case BlePreflightStatus.permissionDenied:
      return ('Bluetooth permissions needed', 'Grant');
    case BlePreflightStatus.permissionPermanentlyDenied:
      return ('Permissions denied', 'Open app settings');
    case BlePreflightStatus.bluetoothOff:
      return ('Turn on Bluetooth', 'Open Bluetooth settings');
    case BlePreflightStatus.locationOff:
      return ('Turn on Location', 'Open Location settings');
    case BlePreflightStatus.unauthorized:
      return ('Bluetooth unavailable', 'Open settings');
    case BlePreflightStatus.unsupported:
      return ('Bluetooth not supported', null);
    case BlePreflightStatus.ready:
      return ('Ready', null);
  }
}
