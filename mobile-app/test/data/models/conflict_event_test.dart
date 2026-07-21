import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/models/conflict_event.dart';

void main() {
  test('ConflictEvent serializes round-trip', () {
    final ev = ConflictEvent(
      patientId: 'p1',
      patientName: 'Umaymah Hussein',
      dataType: 'vital_signs',
      sourceDeviceId: 'dev-2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 41,
      incomingLamport: 42,
      kind: ConflictKind.update,
      fields: const [
        FieldDiff(name: 'heartRate', oldValue: 70, newValue: 88),
      ],
      timestamp: DateTime.utc(2026, 4, 26, 12),
    );
    final round = ConflictEvent.fromJson(ev.toJson());
    expect(round, ev);
  });

  test('FieldDiff equality compares all fields', () {
    expect(
      const FieldDiff(name: 'a', oldValue: 1, newValue: 2),
      const FieldDiff(name: 'a', oldValue: 1, newValue: 2),
    );
    expect(
      const FieldDiff(name: 'a', oldValue: 1, newValue: 2),
      isNot(const FieldDiff(name: 'a', oldValue: 1, newValue: 3)),
    );
  });

  test('ConflictEvent for insert has empty fields list', () {
    final ev = ConflictEvent(
      patientId: 'p1',
      patientName: 'New Patient',
      dataType: 'patient',
      sourceDeviceId: 'dev-2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 0,
      incomingLamport: 5,
      kind: ConflictKind.insert,
      fields: const [],
      timestamp: DateTime.utc(2026, 4, 26, 12),
    );
    expect(ev.fields, isEmpty);
    expect(ev.kind, ConflictKind.insert);
  });
}
