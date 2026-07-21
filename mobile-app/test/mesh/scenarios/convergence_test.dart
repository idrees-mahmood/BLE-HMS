// test/mesh/scenarios/convergence_test.dart
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/testing/report_printer.dart';
import 'package:hms_offline/testing/test_mesh.dart';

void main() {
  group('Scenario A: Convergence', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(virtualPhoneCount: 5, useRelay: true);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('5 phones converge through relay', () async {
      // Seed: each phone creates unique patients.
      final p0 =
          await mesh.phone(0).createPatient(firstName: 'Alice', lastName: 'A');
      await mesh.phone(0).createVital(patientId: p0.patientId, heartRate: 72);

      await mesh.phone(1).createPatient(firstName: 'Bob', lastName: 'B');
      await mesh.phone(1).createPatient(firstName: 'Carol', lastName: 'C');

      await mesh.phone(2).createPatient(firstName: 'Dave', lastName: 'D');

      final p3 =
          await mesh.phone(3).createPatient(firstName: 'Eve', lastName: 'E');
      await mesh
          .phone(3)
          .createVital(patientId: p3.patientId, temperature: 37.2);

      await mesh.phone(4).createPatient(firstName: 'Frank', lastName: 'F');
      await mesh.phone(4).createPatient(firstName: 'Grace', lastName: 'G');

      // Sync all.
      await mesh.syncAll();
      // Second round to ensure full propagation.
      await mesh.syncAll();

      // Verify.
      final report = await mesh.verifyConvergence();
      final integrity = await mesh.verifyIntegrity();

      // ignore: avoid_print
      print(ReportPrinter.formatText(
        scenarioName: 'Convergence',
        config: '5 virtual phones + relay',
        convergence: report,
        integrity: integrity,
      ));

      expect(report.passed, isTrue, reason: report.mismatches.join('\n'));
      expect(integrity.passed, isTrue,
          reason: integrity.missingRecords.join('\n'));

      // All phones should have 7 patients and 2 vitals.
      for (final snap in report.snapshots) {
        expect(snap.patientCount, 7);
        expect(snap.vitalCount, 2);
      }
    });
  });
}
