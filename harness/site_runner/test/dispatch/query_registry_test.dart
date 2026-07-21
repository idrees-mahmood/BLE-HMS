import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/dispatch/query_registry.dart';
import 'package:harness_site_runner/src/dispatch/v1_query_handlers.dart';

import '_fakes.dart';

void main() {
  group('QueryRegistry — dispatch', () {
    test('ListPatients wraps rows in {rows: [...]}', () async {
      final fake = FakeRuntimeFacade()
        ..patientsRows = const [
          {'id': 'P1', 'first_name': 'A'},
          {'id': 'P2', 'first_name': 'B'},
        ];
      final reg = QueryRegistry();
      registerV1QueryHandlers(reg);

      final res = await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'ListPatients',
          params: const {},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.correlationId, 'c1');
      expect(fake.listPatientsCalls, 1);
      final rows =
          (res.result!['rows'] as List<Object?>).cast<Map<String, Object?>>();
      expect(rows, hasLength(2));
      expect(rows.first['id'], 'P1');
    });

    test('GetPatient wraps a single row under "patient"', () async {
      final fake = FakeRuntimeFacade()
        ..patientRow = const {'id': 'P9', 'first_name': 'Z'};
      final reg = QueryRegistry();
      registerV1QueryHandlers(reg);

      final res = await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'GetPatient',
          params: const {'patient_id': 'P9'},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.lastGetPatientId, 'P9');
      expect(res.result!['patient'], isA<Map<String, Object?>>());
      expect((res.result!['patient'] as Map<String, Object?>)['id'], 'P9');
    });

    test('ListBranches passes optional filters', () async {
      final fake = FakeRuntimeFacade();
      final reg = QueryRegistry();
      registerV1QueryHandlers(reg);

      await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'ListBranches',
          params: const {'table_name': 'patient', 'row_id': 'P1'},
        ),
        fake,
      );

      expect(fake.lastListBranchesTable, 'patient');
      expect(fake.lastListBranchesRow, 'P1');
    });

    test('GetDigest returns raw map', () async {
      final fake = FakeRuntimeFacade()
        ..digestRow = const {'lamport': 42, 'patient_hash': 'abc'};
      final reg = QueryRegistry();
      registerV1QueryHandlers(reg);

      final res = await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'GetDigest',
          params: const {},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.result!['lamport'], 42);
      expect(res.result!['patient_hash'], 'abc');
    });

    test('GetEventLog passes since_lamport + wraps rows', () async {
      final fake = FakeRuntimeFacade()
        ..eventLogRows = const [
          {'lamport': 1},
          {'lamport': 2},
        ];
      final reg = QueryRegistry();
      registerV1QueryHandlers(reg);

      final res = await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'GetEventLog',
          params: const {'since_lamport': 5},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.lastGetEventLogSince, 5);
      final rows =
          (res.result!['rows'] as List<Object?>).cast<Map<String, Object?>>();
      expect(rows, hasLength(2));
    });

    test('Unknown kind returns ok=false with unknown_query code', () async {
      final fake = FakeRuntimeFacade();
      final reg = QueryRegistry();
      registerV1QueryHandlers(reg);

      final res = await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'NoSuchQuery',
          params: const {},
        ),
        fake,
      );

      expect(res.ok, isFalse);
      expect(res.error, isNotNull);
      expect(res.error!.code, 'unknown_query');
      expect(res.error!.message, contains('NoSuchQuery'));
    });

    test('Handler exception returns ok=false with query_error code', () async {
      final reg = QueryRegistry()
        ..register('Throws', (rt, p) async {
          throw StateError('kaboom');
        });

      final res = await reg.dispatch(
        WsQueryRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'Throws',
          params: const {},
        ),
        FakeRuntimeFacade(),
      );

      expect(res.ok, isFalse);
      expect(res.error!.code, 'query_error');
      expect(res.error!.message, contains('kaboom'));
    });

    test('knows() reflects registered handlers', () {
      final reg = QueryRegistry();
      expect(reg.knows('ListPatients'), isFalse);
      registerV1QueryHandlers(reg);
      expect(reg.knows('ListPatients'), isTrue);
      expect(reg.knows('GetPatient'), isTrue);
      expect(reg.knows('ListBranches'), isTrue);
      expect(reg.knows('GetDigest'), isTrue);
      expect(reg.knows('GetEventLog'), isTrue);
      expect(reg.knows('NoSuchQuery'), isFalse);
    });
  });
}
