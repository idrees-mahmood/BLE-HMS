import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/screens/conflicts_inbox_screen.dart';

/// In-memory `PatientRepository` — only the methods the inbox screen
/// hits are implemented. Everything else throws so a future caller
/// who silently adds a dependency on this fake hears about it.
class _FakePatientRepository implements PatientRepository {
  _FakePatientRepository(this._byId);

  final Map<String, Patient> _byId;

  @override
  Future<Patient?> findById(String patientId) async => _byId[patientId];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeRecordRepository implements MedicalRecordRepository {
  _FakeRecordRepository(this._byId);

  final Map<String, MedicalRecord> _byId;

  @override
  Future<MedicalRecord?> findById(String recordId) async => _byId[recordId];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

/// Factory for a `Patient` with only the fields the inbox uses
/// (`patientId`, `firstName`, `lastName`). The rest are filled with
/// minimal valid placeholders so the data class can be constructed.
Patient _patient(String id, {required String first, required String last}) =>
    Patient(
      patientId: id,
      firstName: first,
      lastName: last,
      dateOfBirth: DateTime(1990, 1, 1),
      gender: 'unknown',
      registrationDate: DateTime(2024, 1, 1),
      lamportTimestamp: 1,
      originDeviceId: 'd1',
      lastModifiedDeviceId: 'd1',
      lastModifiedAt: DateTime(2024, 1, 1),
      isDeleted: false,
      conflictPending: true,
    );

MedicalRecord _record(
  String id, {
  required String patientId,
  required String recordType,
}) =>
    MedicalRecord(
      recordId: id,
      patientId: patientId,
      recordDate: DateTime(2024, 1, 1),
      recordType: recordType,
      recordData: '{}',
      recordedBy: 'staff',
      recordedByRole: 'nurse',
      status: 'active',
      lamportTimestamp: 1,
      originDeviceId: 'd1',
      lastModifiedDeviceId: 'd1',
      lastModifiedAt: DateTime(2024, 1, 1),
      isDeleted: false,
      conflictPending: true,
    );

ConflictBranchSummary _summary({
  required String table,
  required String rowId,
  required int branchCount,
  required DateTime observedAt,
}) =>
    ConflictBranchSummary(
      tableName: table,
      rowId: rowId,
      branchCount: branchCount,
      latestObservedAt: observedAt,
    );

void main() {
  group('ConflictsInboxScreen', () {
    final fixedNow = DateTime(2024, 6, 1, 12, 0);

    testWidgets('empty state — shows "No unresolved conflicts" message',
        (tester) async {
      final ctrl = StreamController<List<ConflictBranchSummary>>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: ConflictsInboxScreen(
          summariesStream: ctrl.stream,
          patientRepo: _FakePatientRepository(const {}),
          recordRepo: _FakeRecordRepository(const {}),
          onOpenResolution: (_, __) {},
          clock: () => fixedNow,
        ),
      ));
      ctrl.add(const []);
      await tester.pumpAndSettle();

      expect(find.text('No unresolved conflicts'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    });

    testWidgets('renders patient + record rows with friendly titles',
        (tester) async {
      final p1 = _patient('P1', first: 'Alice', last: 'Smith');
      final r7Patient = _patient('P7', first: 'Bob', last: 'Jones');
      final r7 =
          _record('R7', patientId: 'P7', recordType: 'lab_result');
      final summaries = <ConflictBranchSummary>[
        _summary(
          table: 'patients',
          rowId: 'P1',
          branchCount: 2,
          observedAt: fixedNow.subtract(const Duration(minutes: 5)),
        ),
        _summary(
          table: 'medical_records',
          rowId: 'R7',
          branchCount: 1,
          observedAt: fixedNow.subtract(const Duration(hours: 2)),
        ),
      ];

      final ctrl = StreamController<List<ConflictBranchSummary>>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: ConflictsInboxScreen(
          summariesStream: ctrl.stream,
          patientRepo: _FakePatientRepository({'P1': p1, 'P7': r7Patient}),
          recordRepo: _FakeRecordRepository({'R7': r7}),
          onOpenResolution: (_, __) {},
          clock: () => fixedNow,
        ),
      ));
      ctrl.add(summaries);
      await tester.pumpAndSettle();

      // Group headers — patient count + record count, patients first.
      expect(find.text('Patients (1)'), findsOneWidget);
      expect(find.text('Medical records (1)'), findsOneWidget);

      // Friendly titles.
      expect(find.text('Patient Alice Smith'), findsOneWidget);
      expect(find.text('Record lab_result for Bob'), findsOneWidget);

      // Subtitle formatting — "{n} version(s) · last seen {relative}".
      expect(find.text('2 versions · last seen 5 minutes ago'),
          findsOneWidget);
      expect(find.text('1 version · last seen 2 hours ago'),
          findsOneWidget);

      // Tappable chevrons.
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
    });

    testWidgets('tap fires onOpenResolution with table + rowId',
        (tester) async {
      final ctrl = StreamController<List<ConflictBranchSummary>>();
      addTearDown(ctrl.close);
      final taps = <(String, String)>[];

      await tester.pumpWidget(MaterialApp(
        home: ConflictsInboxScreen(
          summariesStream: ctrl.stream,
          patientRepo: _FakePatientRepository({
            'P1': _patient('P1', first: 'Alice', last: 'Smith'),
          }),
          recordRepo: _FakeRecordRepository(const {}),
          onOpenResolution: (t, id) => taps.add((t, id)),
          clock: () => fixedNow,
        ),
      ));
      ctrl.add([
        _summary(
          table: 'patients',
          rowId: 'P1',
          branchCount: 2,
          observedAt: fixedNow,
        ),
      ]);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Patient Alice Smith'));
      await tester.pumpAndSettle();

      expect(taps, [('patients', 'P1')]);
    });

    testWidgets('reacts to new summaries — adds, then drains', (tester) async {
      final ctrl = StreamController<List<ConflictBranchSummary>>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: ConflictsInboxScreen(
          summariesStream: ctrl.stream,
          patientRepo: _FakePatientRepository({
            'P1': _patient('P1', first: 'Alice', last: 'Smith'),
            'P2': _patient('P2', first: 'Carol', last: 'Doe'),
          }),
          recordRepo: _FakeRecordRepository(const {}),
          onOpenResolution: (_, __) {},
          clock: () => fixedNow,
        ),
      ));

      // First tick — one row.
      ctrl.add([
        _summary(
          table: 'patients',
          rowId: 'P1',
          branchCount: 2,
          observedAt: fixedNow,
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Patient Alice Smith'), findsOneWidget);
      expect(find.text('Patients (1)'), findsOneWidget);

      // Second tick — second row appears.
      ctrl.add([
        _summary(
          table: 'patients',
          rowId: 'P1',
          branchCount: 2,
          observedAt: fixedNow,
        ),
        _summary(
          table: 'patients',
          rowId: 'P2',
          branchCount: 3,
          observedAt: fixedNow,
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Patients (2)'), findsOneWidget);
      expect(find.text('Patient Carol Doe'), findsOneWidget);

      // Third tick — queue drains to empty.
      ctrl.add(const []);
      await tester.pumpAndSettle();
      expect(find.text('No unresolved conflicts'), findsOneWidget);
      expect(find.text('Patient Alice Smith'), findsNothing);
    });

    testWidgets('falls back to rowId title when patient lookup is null',
        (tester) async {
      final ctrl = StreamController<List<ConflictBranchSummary>>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: ConflictsInboxScreen(
          summariesStream: ctrl.stream,
          patientRepo: _FakePatientRepository(const {}),
          recordRepo: _FakeRecordRepository(const {}),
          onOpenResolution: (_, __) {},
          clock: () => fixedNow,
        ),
      ));
      ctrl.add([
        _summary(
          table: 'patients',
          rowId: 'P-unknown',
          branchCount: 1,
          observedAt: fixedNow,
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('Patient P-unknown'), findsOneWidget);
    });
  });

  group('formatRelativeTime', () {
    final now = DateTime(2024, 6, 1, 12, 0);

    test('< 60s → "just now"', () {
      expect(formatRelativeTime(now.subtract(const Duration(seconds: 30)), now),
          'just now');
    });

    test('60s+ → minutes', () {
      expect(formatRelativeTime(now.subtract(const Duration(minutes: 1)), now),
          '1 minute ago');
      expect(formatRelativeTime(now.subtract(const Duration(minutes: 5)), now),
          '5 minutes ago');
    });

    test('60min+ → hours', () {
      expect(formatRelativeTime(now.subtract(const Duration(hours: 1)), now),
          '1 hour ago');
      expect(formatRelativeTime(now.subtract(const Duration(hours: 23)), now),
          '23 hours ago');
    });

    test('24h+ → days', () {
      expect(formatRelativeTime(now.subtract(const Duration(days: 1)), now),
          '1 day ago');
      expect(formatRelativeTime(now.subtract(const Duration(days: 3)), now),
          '3 days ago');
    });

    test('clock skew (future observed_at) → "just now"', () {
      expect(formatRelativeTime(now.add(const Duration(minutes: 5)), now),
          'just now');
    });
  });
}
