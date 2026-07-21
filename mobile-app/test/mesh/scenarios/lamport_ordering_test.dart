// test/mesh/scenarios/lamport_ordering_test.dart
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/testing/fault_config.dart';
import 'package:hms_offline/testing/test_mesh.dart';

void main() {
  group('Scenario E: Lamport Ordering', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(
        virtualPhoneCount: 2,
        useRelay: true,
        faultConfig: const FaultConfig(reorderMessages: true),
      );
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('out-of-order messages are applied correctly', () async {
      // Phone-0 creates 3 patients (clock: 1, 2, 3).
      await mesh.phone(0).createPatient(firstName: 'R1', lastName: 'First');
      await mesh.phone(0).createPatient(firstName: 'R2', lastName: 'Second');
      await mesh.phone(0).createPatient(firstName: 'R3', lastName: 'Third');

      // Sync — messages may arrive out of order due to reorderMessages.
      await mesh.syncAll();
      await mesh.syncAll();

      // Verify: all 3 records exist on phone-1.
      final p1 = await mesh.phone(1).allPatients();
      expect(p1.length, 3);

      // Verify: phone-1's clock advanced correctly (should be > 3).
      expect(mesh.phone(1).lamportClockValue, greaterThan(3));
    });
  });
}
