import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';
import 'package:hms_offline/features/sync/widgets/conflict_toast_host.dart';

void main() {
  testWidgets('shows snackbar when ConflictNotifier emits an update',
      (tester) async {
    final notifier = ConflictNotifier();
    addTearDown(notifier.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConflictToastHost(
          notifier: notifier,
          onViewTapped: (_) {},
          child: const Center(child: Text('content')),
        ),
      ),
    ));

    notifier.captureUpdate(
      patientId: 'p1',
      patientName: 'Umaymah Hussein',
      dataType: 'vital_signs',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Dr. Hussein',
      localLamport: 10,
      incomingLamport: 12,
      before: {'heartRate': 70},
      after: {'heartRate': 88},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Updated by Dr. Hussein'), findsOneWidget);
    expect(find.textContaining('Umaymah Hussein'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
  });

  testWidgets('insert toast carries new-from title', (tester) async {
    final notifier = ConflictNotifier();
    addTearDown(notifier.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConflictToastHost(
          notifier: notifier,
          child: const SizedBox.shrink(),
        ),
      ),
    ));

    notifier.captureInsert(
      patientId: 'p1',
      patientName: 'New Patient',
      dataType: 'patient',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Nurse Adams',
      incomingLamport: 5,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('New from Nurse Adams'), findsOneWidget);
  });

  testWidgets('onViewTapped fires when View pressed', (tester) async {
    final notifier = ConflictNotifier();
    addTearDown(notifier.dispose);
    ConflictEvent? tapped;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConflictToastHost(
          notifier: notifier,
          onViewTapped: (ev) => tapped = ev,
          child: const SizedBox.shrink(),
        ),
      ),
    ));

    notifier.captureUpdate(
      patientId: 'p1',
      patientName: 'X',
      dataType: 'vital_signs',
      sourceDeviceId: 'd2',
      sourceStaffName: 'Y',
      localLamport: 1,
      incomingLamport: 2,
      before: {'a': 1},
      after: {'a': 2},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('View'));
    await tester.pump();
    expect(tapped, isNotNull);
    expect(tapped!.patientId, 'p1');
  });

  testWidgets('ConflictKind.raised shows Review snackbar', (tester) async {
    final notifier = ConflictNotifier();
    addTearDown(notifier.dispose);
    ConflictEvent? reviewed;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConflictToastHost(
          notifier: notifier,
          onViewTapped: (ev) => reviewed = ev,
          child: const SizedBox.shrink(),
        ),
      ),
    ));

    notifier.onConflictRaised(
      table: 'patients',
      rowId: 'p-xyz',
      sourceDeviceId: 'phone-2',
      incomingLamport: 17,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Concurrent edit on patients'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);

    await tester.tap(find.text('Review'));
    await tester.pump();
    expect(reviewed, isNotNull);
    expect(reviewed!.kind, ConflictKind.raised);
  });

  testWidgets('ConflictKind.resolvedRemotely shows passive snackbar (no Review)',
      (tester) async {
    final notifier = ConflictNotifier();
    addTearDown(notifier.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConflictToastHost(
          notifier: notifier,
          onViewTapped: (_) {},
          child: const SizedBox.shrink(),
        ),
      ),
    ));

    notifier.onRemoteResolution(
      table: 'medical_records',
      rowId: 'r-1',
      sourceDeviceId: 'phone-3',
      incomingLamport: 23,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Conflict resolved remotely'), findsOneWidget);
    // No "Review" action on this variant.
    expect(find.text('Review'), findsNothing);
    expect(find.text('View'), findsNothing);
  });

  testWidgets(
      'showInboundToasts=false suppresses raised toast but resolvedRemotely '
      'still fires', (tester) async {
    final notifier = ConflictNotifier();
    addTearDown(notifier.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ConflictToastHost(
          notifier: notifier,
          onViewTapped: (_) {},
          showInboundToasts: () => false,
          child: const SizedBox.shrink(),
        ),
      ),
    ));

    notifier.onConflictRaised(
      table: 'patients',
      rowId: 'p-1',
      sourceDeviceId: 'phone-2',
      incomingLamport: 1,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Concurrent edit on patients'), findsNothing);

    // Resolved-remotely is NOT gated by the setting.
    notifier.onRemoteResolution(
      table: 'patients',
      rowId: 'p-1',
      sourceDeviceId: 'phone-2',
      incomingLamport: 2,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Conflict resolved remotely'), findsOneWidget);
  });
}
