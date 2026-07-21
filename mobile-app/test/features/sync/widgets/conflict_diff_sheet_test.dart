import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/sync/widgets/conflict_diff_sheet.dart';

void main() {
  Widget wrap(ConflictEvent ev) => MaterialApp(
        home: Scaffold(body: ConflictDiffSheet(event: ev)),
      );

  testWidgets('renders update with field-level diff', (tester) async {
    await tester.pumpWidget(wrap(ConflictEvent(
      patientId: 'p1',
      patientName: 'Umaymah',
      dataType: 'vital_signs',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 10,
      incomingLamport: 12,
      kind: ConflictKind.update,
      fields: const [
        FieldDiff(name: 'heartRate', oldValue: 70, newValue: 88),
      ],
      timestamp: DateTime(2026, 4, 26, 12),
    )));

    expect(find.text('Updated by Dr. Hussein'), findsOneWidget);
    expect(find.text('Umaymah'), findsOneWidget);
    expect(find.text('heartRate'), findsOneWidget);
    expect(find.text('70'), findsOneWidget);
    expect(find.text('88'), findsOneWidget);
  });

  testWidgets('insert renders new-record message', (tester) async {
    await tester.pumpWidget(wrap(ConflictEvent(
      patientId: 'p1',
      patientName: 'New Patient',
      dataType: 'patient',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 0,
      incomingLamport: 5,
      kind: ConflictKind.insert,
      fields: const [],
      timestamp: DateTime(2026, 4, 26, 12),
    )));

    expect(find.text('New record from Dr. Hussein'), findsOneWidget);
    expect(find.textContaining('A new record was added'), findsOneWidget);
  });

  testWidgets('tombstone renders deleted message', (tester) async {
    await tester.pumpWidget(wrap(ConflictEvent(
      patientId: 'p1',
      patientName: 'Umaymah',
      dataType: 'patient',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 0,
      incomingLamport: 99,
      kind: ConflictKind.tombstone,
      fields: const [],
      timestamp: DateTime(2026, 4, 26, 12),
    )));

    expect(find.textContaining('Deleted on'), findsOneWidget);
    expect(find.textContaining('soft-deleted remotely'), findsOneWidget);
  });
}
