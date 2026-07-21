import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';

void main() {
  late ConflictNotifier notifier;

  setUp(() => notifier = ConflictNotifier());
  tearDown(() => notifier.dispose());

  test('captureUpdate emits a ConflictEvent with field diffs', () async {
    final fut = notifier.events.first;
    notifier.captureUpdate(
      patientId: 'p1',
      patientName: 'Umaymah',
      dataType: 'vital_signs',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 10,
      incomingLamport: 12,
      before: {'heartRate': 70, 'lastModifiedAt': 't1'},
      after: {'heartRate': 88, 'lastModifiedAt': 't2'},
    );
    final ev = await fut;
    expect(ev.kind, ConflictKind.update);
    expect(ev.fields.map((f) => f.name).toList(), ['heartRate']);
    expect(ev.fields.first.oldValue, 70);
    expect(ev.fields.first.newValue, 88);
    expect(ev.sourceStaffName, 'Dr. Hussein');
  });

  test('captureInsert emits with empty fields list and ConflictKind.insert',
      () async {
    final fut = notifier.events.first;
    notifier.captureInsert(
      patientId: 'p1',
      patientName: 'Umaymah',
      dataType: 'patient',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      incomingLamport: 5,
    );
    final ev = await fut;
    expect(ev.kind, ConflictKind.insert);
    expect(ev.fields, isEmpty);
    expect(ev.localLamport, 0);
  });

  test('captureUpdate with only timestamp changes emits nothing', () async {
    var emitted = 0;
    final sub = notifier.events.listen((_) => emitted++);
    notifier.captureUpdate(
      patientId: 'p1',
      patientName: 'X',
      dataType: 'patient',
      sourceDeviceId: 'd2',
      sourceStaffName: 'X',
      localLamport: 1,
      incomingLamport: 2,
      before: {'lastModifiedAt': 't1', 'syncMetadata': 'a'},
      after: {'lastModifiedAt': 't2', 'syncMetadata': 'b'},
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(emitted, 0);
    await sub.cancel();
  });

  test('captureTombstone emits ConflictKind.tombstone', () async {
    final fut = notifier.events.first;
    notifier.captureTombstone(
      patientId: 'p1',
      patientName: 'Umaymah',
      dataType: 'patient',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      incomingLamport: 99,
    );
    final ev = await fut;
    expect(ev.kind, ConflictKind.tombstone);
    expect(ev.fields, isEmpty);
  });
}
