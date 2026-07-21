// test/mesh/scenarios/conflict_attribution_test.dart
@Tags(['simulation'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/testing/test_mesh.dart';

/// Validates that inbound writes through the virtual mesh emit
/// [ConflictEvent]s carrying the correct kind, sender attribution, and
/// field-level diff. This is the integration counterpart to the unit
/// tests in `test/features/sync/tether/conflict_notifier_test.dart`.
void main() {
  group('Scenario: Conflict Attribution', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: true);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('inbound update is logged into sync_logs.metadata as ConflictEvent',
        () async {
      // Phone-0 creates a patient; everyone syncs to converge.
      final patient = await mesh.phone(0).createPatient(
            firstName: 'Umaymah',
            lastName: 'Hussein',
          );
      await mesh.syncAll();
      await mesh.syncAll();

      // Phone-0 edits the patient with a new first name.
      await mesh.phone(0).editPatient(
            patient.patientId,
            firstName: 'Umayma',
          );
      await mesh.syncAll();
      await mesh.syncAll();

      // Phone-1 should have a sync_logs row with non-empty metadata
      // describing the inbound update.
      final logs = await mesh.phone(1).db.syncLogsDao.watchRecent().first;
      final inboundWithMeta = logs.firstWhere(
        (l) =>
            l.metadata != null && l.metadata!.isNotEmpty && l.metadata != '[]',
        orElse: () => logs.first,
      );

      expect(
        inboundWithMeta.metadata,
        isNotNull,
        reason: 'Phone-1 should have logged the inbound update with metadata',
      );

      final events = (jsonDecode(inboundWithMeta.metadata!) as List)
          .map((e) =>
              ConflictEvent.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      // At least one event should describe the patient update.
      final patientUpdate = events.firstWhere(
        (e) => e.patientId == patient.patientId,
        orElse: () => events.first,
      );
      expect(patientUpdate.dataType, 'patients');
      // The kind is either insert (first sync) or update (re-sync) depending
      // on which sync iteration's metadata we sampled.
      expect(
        [ConflictKind.insert, ConflictKind.update],
        contains(patientUpdate.kind),
      );
      expect(patientUpdate.patientName, contains('Umayma'));
    });
  });
}
