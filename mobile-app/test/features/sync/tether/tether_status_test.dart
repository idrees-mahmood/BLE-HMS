import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

void main() {
  test('TetherStatus equality compares state and data', () {
    expect(const Idle(), const Idle());
    expect(
      const Tethered(
        deviceId: 'd',
        deviceName: 'n',
        rssi: -60,
        lastSyncAt: null,
      ),
      const Tethered(
        deviceId: 'd',
        deviceName: 'n',
        rssi: -60,
        lastSyncAt: null,
      ),
    );
    // Different RSSI should not be equal.
    expect(
      const Tethered(
        deviceId: 'd',
        deviceName: 'n',
        rssi: -60,
        lastSyncAt: null,
      ),
      isNot(const Tethered(
        deviceId: 'd',
        deviceName: 'n',
        rssi: -65,
        lastSyncAt: null,
      )),
    );
  });

  test('isReady true only for Tethered', () {
    expect(const Idle().isReady, isFalse);
    expect(const Searching().isReady, isFalse);
    expect(
      const Tethered(
        deviceId: 'd',
        deviceName: 'n',
        rssi: -60,
        lastSyncAt: null,
      ).isReady,
      isTrue,
    );
    expect(const PermissionMissing(which: 'bluetooth').isReady, isFalse);
    expect(const AdapterOff().isReady, isFalse);
    expect(const Reconnecting(attempt: 1).isReady, isFalse);
  });

  test('Tethered.copyWith updates lastSyncAt only', () {
    const original = Tethered(
      deviceId: 'd',
      deviceName: 'n',
      rssi: -55,
      lastSyncAt: null,
    );
    final t = DateTime.utc(2026, 4, 26);
    final updated = original.copyWith(lastSyncAt: t);
    expect(updated.deviceId, 'd');
    expect(updated.rssi, -55);
    expect(updated.lastSyncAt, t);
  });
}
