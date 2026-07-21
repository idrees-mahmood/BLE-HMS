/// Registry of executable scenarios the director can dispatch action
/// timelines for.
///
/// Bridges the gap between ScenarioWatcher (which discovers metadata
/// from `example/*.dart` subprocess output) and ActionScheduler (which
/// needs the live in-process Scenario object with .steps + .actions).
///
/// V1 vocabulary: the 12-record-late-join + divergence-sync evaluation
/// scenarios. Existing example/01..06 scenarios stay subprocess-
/// discovered for metadata; they'll register here once they need
/// server-driven action dispatch (today they're laptop-driven via
/// seed-plan).
library;

import '../role.dart';
import '../scenario.dart';

/// Build the 12-record-late-join scenario. Lives in lib/ so the
/// director can import it; the file under example/evaluation/ is the
/// CLI wrapper for `dart run --metadata-only` discovery.
Scenario twelveRecordLateJoin() => scenario('12-record-late-join', (s) {
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2,
          site: 'A',
          kind: RoleKind.sim,
          deviceId: 'sim-A2',
          joinAt: const Duration(seconds: 30));

      for (var i = 0; i < 12; i++) {
        s.at(seconds: i).parallel([
          s.role(1).createPatient(
                patientId: 'P${i + 1}',
                firstName: 'Patient${i + 1}',
              ),
        ]);
      }

      s.expect(s.convergesWithin(const Duration(seconds: 60)));
      s.expect(s.allRolesAgree(table: 'patients'));
      s.expect(s.rowCountParity(table: 'patients', expected: 12));
      s.expect(s.noLamportRegressions());
      s.expect(s.endToEndLatencyP99(under: const Duration(seconds: 45)));
    });

/// Build the divergence-sync scenario.
///
/// Phone 1 ("TestPhone-1") spins up at T+0 and writes 1 patient
/// followed by 10 diagnostic medical records over T+0..T+10. Phone 2
/// joins at T+20 (joinAt) and converges via anti-entropy through the
/// ESP. Validates mixed-table reconciliation (patient + medical_records
/// in one round) and parent-row-first FK safety across late-join — the
/// 12-record-late-join scenario doesn't exercise either property.
///
/// Diagnostic content is deterministic-but-varied: each record's
/// recordData is seeded from its index so reproducibility holds across
/// runs. Severity cycles {mild, moderate, severe}.
Scenario divergenceSync() => scenario('divergence-sync', (s) {
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-test-1');
      s.role(2,
          site: 'A',
          kind: RoleKind.sim,
          deviceId: 'sim-test-2',
          joinAt: const Duration(seconds: 20));

      const patientId = 'div-P1';
      s.at(seconds: 0).parallel([
        s.role(1).createPatient(
              patientId: patientId,
              firstName: 'TestPhone',
              lastName: 'Patient',
            ),
      ]);

      const symptoms = [
        'pyrexia',
        'tachycardia',
        'hypotension',
        'dyspnoea',
        'somnolence',
        'leucocytosis',
        'jaundice',
        'pruritus',
        'ataxia',
        'pallor',
      ];
      const severities = ['mild', 'moderate', 'severe'];
      for (var i = 0; i < 10; i++) {
        final seedHex =
            (i * 0x9e3779b1 & 0xFFFF).toRadixString(16).padLeft(4, '0');
        s.at(seconds: i + 1).parallel([
          s.role(1).createRecord(
                recordId: 'div-R${i + 1}',
                patientId: patientId,
                recordType: 'diagnosis',
                recordData: 'Diagnosis #${i + 1}: ${symptoms[i]} '
                    '(seed $seedHex)',
                severity: severities[i % 3],
                status: 'active',
              ),
        ]);
      }

      // T+20: phone 2 joins (joinAt above). SimPhoneNode's on-Tethered
      // handshake in TetherSession fires performSync + announceDigest,
      // which initiates the anti-entropy round that drains all 11 rows
      // to phone 2 via the ESP.
      //
      // Convergence budget: 30s after the last write (T+10 + 40s).
      s.expect(s.convergesWithin(const Duration(seconds: 40)));
      s.expect(s.allRolesAgree(table: 'patients'));
      s.expect(s.rowCountParity(table: 'patients', expected: 1));
      s.expect(s.rowCountParity(table: 'medical_records', expected: 10));
      s.expect(s.noLamportRegressions());
    });

/// Map of scenario name → builder. Director's RunCoordinator wires
/// this as its `scenarioBuilderLookup`. A null lookup means the
/// scenario is metadata-only and the director skips ActionScheduler
/// instantiation (laptop drives it the old way).
final Map<String, Scenario Function()> kScenarioBuilders = {
  '12-record-late-join': twelveRecordLateJoin,
  'divergence-sync': divergenceSync,
};

/// Convenience lookup matching the `ScenarioBuilderLookup` typedef.
Scenario? scenarioBuilderByName(String name) {
  final builder = kScenarioBuilders[name];
  return builder == null ? null : builder();
}
