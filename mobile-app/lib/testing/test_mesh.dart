// test/mesh/core/test_mesh.dart
import 'package:hms_offline/features/sync/ble_manager.dart';

import 'convergence_report.dart';
import 'fault_config.dart';
import 'in_process_transport.dart';
import 'message_bus.dart';
import 'virtual_esp32_relay.dart';
import 'virtual_phone.dart';

class TestMesh {
  final int virtualPhoneCount;
  final bool useRelay;
  final FaultConfig faultConfig;

  late MessageBus bus;
  VirtualEsp32Relay? relay;
  final List<VirtualPhone> _phones = [];
  late Stopwatch _stopwatch;

  TestMesh({
    required this.virtualPhoneCount,
    this.useRelay = true,
    this.faultConfig = FaultConfig.none,
  });

  VirtualPhone phone(int index) => _phones[index];
  List<VirtualPhone> get phones => List.unmodifiable(_phones);
  int get phoneCount => _phones.length;

  Future<void> setup() async {
    bus = MessageBus(faultConfig: faultConfig);
    _stopwatch = Stopwatch()..start();

    String? relayId;
    if (useRelay) {
      relayId = 'esp32-relay-sim';
      relay = VirtualEsp32Relay(deviceId: relayId, bus: bus);
    }

    for (var i = 0; i < virtualPhoneCount; i++) {
      final id = 'virtual-${i.toString().padLeft(2, '0')}';
      final name = 'V-Phone-${i + 1}';

      final transport = InProcessTransport(
        deviceId: id,
        deviceName: name,
        bus: bus,
        relayDeviceId: relayId,
      );

      // Register relay peer info so readPeerInfo works.
      if (relayId != null) {
        transport.registerPeerInfo(PeerDeviceInfo(
          deviceId: relayId,
          deviceName: 'VirtualEsp32Relay',
          deviceType: 'esp32_relay',
          lamportClock: 0,
        ));
      }

      // Register other phone peer info for direct P2P.
      // (Will be populated after all phones are created.)

      final phone = VirtualPhone(
        deviceId: id,
        deviceName: name,
        transport: transport,
      );
      await phone.setup();
      _phones.add(phone);
    }

    // Register peer info for all phones on all transports.
    for (final phone in _phones) {
      for (final other in _phones) {
        if (other.deviceId != phone.deviceId) {
          (phone.transport as InProcessTransport).registerPeerInfo(
            PeerDeviceInfo(
              deviceId: other.deviceId,
              deviceName: other.deviceName,
              deviceType: 'mobile',
              lamportClock: 0,
            ),
          );
        }
      }
    }
  }

  /// All phones sync through the relay (or directly if no relay).
  Future<void> syncAll() async {
    final target = relay?.deviceId ?? _phones.first.deviceId;
    for (final phone in _phones) {
      try {
        await phone.syncWith(target);
      } catch (_) {
        // Sync errors are expected in fault injection scenarios.
      }
    }
    // Drain any fire-and-forget processDataUpdate calls triggered by
    // transport events during the sync round.
    for (final phone in _phones) {
      await phone.drainPendingUpdates();
    }
  }

  /// Two specific phones sync directly.
  Future<void> syncPair(int indexA, int indexB) async {
    final a = _phones[indexA];
    final b = _phones[indexB];
    await a.syncWith(b.deviceId);
    await b.syncWith(a.deviceId);
  }

  void partition(List<int> groupA, List<int> groupB) {
    bus.partition(
      groupA.map((i) => _phones[i].deviceId).toList(),
      groupB.map((i) => _phones[i].deviceId).toList(),
    );
  }

  void healPartition() {
    bus.healPartition();
  }

  Future<ConvergenceReport> verifyConvergence() async {
    _stopwatch.stop();
    final snapshots = <DeviceSnapshot>[];

    for (final phone in _phones) {
      final patients = await phone.allPatients();
      final vitals = await phone.allVitals();
      final records = await phone.allRecords();
      snapshots.add(DeviceSnapshot(
        deviceId: phone.deviceId,
        deviceName: phone.deviceName,
        patientCount: patients.length,
        vitalCount: vitals.length,
        recordCount: records.length,
        patientIds: patients.map((p) => p.patientId).toSet(),
        vitalIds: vitals.map((v) => v.vitalId).toSet(),
        recordIds: records.map((r) => r.recordId).toSet(),
      ));
    }

    // Check all phones have the same sets.
    final referencePatients = snapshots.first.patientIds;
    final referenceVitals = snapshots.first.vitalIds;
    final referenceRecords = snapshots.first.recordIds;
    final mismatches = <String>[];

    for (final snap in snapshots.skip(1)) {
      if (!_setEquals(snap.patientIds, referencePatients)) {
        mismatches.add('${snap.deviceName}: patients differ '
            '(has ${snap.patientCount}, expected ${referencePatients.length})');
      }
      if (!_setEquals(snap.vitalIds, referenceVitals)) {
        mismatches.add('${snap.deviceName}: vitals differ '
            '(has ${snap.vitalCount}, expected ${referenceVitals.length})');
      }
      if (!_setEquals(snap.recordIds, referenceRecords)) {
        mismatches.add('${snap.deviceName}: records differ '
            '(has ${snap.recordCount}, expected ${referenceRecords.length})');
      }
    }

    return ConvergenceReport(
      passed: mismatches.isEmpty,
      totalDuration: _stopwatch.elapsed,
      totalMessagesExchanged: bus.totalMessagesRouted,
      snapshots: snapshots,
      mismatches: mismatches,
    );
  }

  Future<IntegrityReport> verifyIntegrity() async {
    // Collect all IDs ever created.
    final allCreatedPatients = <String>{};
    final allCreatedVitals = <String>{};
    for (final phone in _phones) {
      allCreatedPatients.addAll(phone.createdPatientIds);
      allCreatedVitals.addAll(phone.createdVitalIds);
    }
    final totalCreated = allCreatedPatients.length + allCreatedVitals.length;

    final missing = <String>[];
    final phantoms = <String>[];
    final duplicates = <String>[];

    for (final phone in _phones) {
      final patients = await phone.allPatients();
      final patientIds = patients.map((p) => p.patientId).toSet();

      for (final id in allCreatedPatients) {
        if (!patientIds.contains(id)) {
          missing.add('${phone.deviceName} missing patient $id');
        }
      }
      for (final id in patientIds) {
        if (!allCreatedPatients.contains(id)) {
          phantoms.add('${phone.deviceName} has phantom patient $id');
        }
      }
      if (patientIds.length != patients.length) {
        duplicates.add('${phone.deviceName} has duplicate patients');
      }
    }

    return IntegrityReport(
      passed: missing.isEmpty && phantoms.isEmpty && duplicates.isEmpty,
      totalUniqueRecords: totalCreated,
      missingRecords: missing,
      phantomRecords: phantoms,
      duplicateRecords: duplicates,
    );
  }

  bool _setEquals<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);

  Future<void> teardown() async {
    for (final phone in _phones) {
      await phone.teardown();
    }
    relay?.dispose();
    _phones.clear();
  }
}
