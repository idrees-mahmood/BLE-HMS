import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/dispatch/action_registry.dart';
import 'package:harness_site_runner/src/dispatch/node_dispatcher.dart';
import 'package:harness_site_runner/src/dispatch/query_registry.dart';
import 'package:harness_site_runner/src/dispatch/v1_action_handlers.dart';
import 'package:harness_site_runner/src/dispatch/v1_query_handlers.dart';

import '_fakes.dart';

void main() {
  group('NodeDispatcher — routing', () {
    test('routes WsActionRequest to the matching runtime', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final fake = FakeRuntimeFacade();
      final actionReg = ActionRegistry();
      registerV1ActionHandlers(actionReg);
      final queryReg = QueryRegistry();
      registerV1QueryHandlers(queryReg);

      final dispatcher = NodeDispatcher(
        actionRegistry: actionReg,
        queryRegistry: queryReg,
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: {'sim-A1': fake},
      );
      await dispatcher.start();

      inbound.add(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreatePatient',
          params: const {'first_name': 'X'},
        ),
      );
      await _settle();
      expect(outbound, hasLength(1));
      expect(outbound.single, isA<WsActionResponse>());
      final res = outbound.single as WsActionResponse;
      expect(res.ok, isTrue);
      expect(res.correlationId, 'c1');
      expect(fake.createPatientCalls, hasLength(1));
      expect(fake.createPatientCalls.single.firstName, 'X');

      await dispatcher.stop();
      await inbound.close();
    });

    test('routes WsQueryRequest to the matching runtime', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final fake = FakeRuntimeFacade();
      final actionReg = ActionRegistry();
      registerV1ActionHandlers(actionReg);
      final queryReg = QueryRegistry();
      registerV1QueryHandlers(queryReg);

      final dispatcher = NodeDispatcher(
        actionRegistry: actionReg,
        queryRegistry: queryReg,
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: {'sim-A1': fake},
      );
      await dispatcher.start();

      inbound.add(
        WsQueryRequest(
          correlationId: 'q1',
          targetDeviceId: 'sim-A1',
          kind: 'ListPatients',
          params: const {},
        ),
      );
      await _settle();
      expect(outbound, hasLength(1));
      final res = outbound.single as WsQueryResponse;
      expect(res.ok, isTrue);
      expect(res.correlationId, 'q1');
      expect(fake.listPatientsCalls, 1);

      await dispatcher.stop();
      await inbound.close();
    });

    test('ignores non action/query messages', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final dispatcher = NodeDispatcher(
        actionRegistry: ActionRegistry(),
        queryRegistry: QueryRegistry(),
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: const {},
      );
      await dispatcher.start();

      inbound.add(
        WsEventBatch(events: const []),
      );
      await _settle();
      expect(outbound, isEmpty);

      await dispatcher.stop();
      await inbound.close();
    });
  });

  group('NodeDispatcher — missing target', () {
    test('action against unregistered device → device_not_found', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final actionReg = ActionRegistry();
      registerV1ActionHandlers(actionReg);
      final dispatcher = NodeDispatcher(
        actionRegistry: actionReg,
        queryRegistry: QueryRegistry(),
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: const {},
      );
      await dispatcher.start();
      inbound.add(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreatePatient',
          params: const {'first_name': 'X'},
        ),
      );
      await _settle();
      final res = outbound.single as WsActionResponse;
      expect(res.ok, isFalse);
      expect(res.error!.code, 'device_not_found');
      expect(res.correlationId, 'c1');

      await dispatcher.stop();
      await inbound.close();
    });

    test('query against unregistered device → device_not_found', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final queryReg = QueryRegistry();
      registerV1QueryHandlers(queryReg);
      final dispatcher = NodeDispatcher(
        actionRegistry: ActionRegistry(),
        queryRegistry: queryReg,
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: const {},
      );
      await dispatcher.start();
      inbound.add(
        WsQueryRequest(
          correlationId: 'q1',
          targetDeviceId: 'sim-A1',
          kind: 'ListPatients',
          params: const {},
        ),
      );
      await _settle();
      final res = outbound.single as WsQueryResponse;
      expect(res.ok, isFalse);
      expect(res.error!.code, 'device_not_found');
      expect(res.correlationId, 'q1');

      await dispatcher.stop();
      await inbound.close();
    });
  });

  group('NodeDispatcher — per-device serial queue', () {
    test('same-device actions execute serially', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final hold1 = Completer<void>();
      final hold2 = Completer<void>();
      final fake = _SlowFake(holds: [hold1.future, hold2.future]);

      final reg = ActionRegistry()
        ..register('Slow', (rt, p) async {
          await (rt as _SlowFake).execute();
          return null;
        });
      final dispatcher = NodeDispatcher(
        actionRegistry: reg,
        queryRegistry: QueryRegistry(),
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: {'sim-A1': fake},
      );
      await dispatcher.start();

      inbound.add(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'Slow',
          params: const {},
        ),
      );
      inbound.add(
        WsActionRequest(
          correlationId: 'c2',
          targetDeviceId: 'sim-A1',
          kind: 'Slow',
          params: const {},
        ),
      );

      await _settle();
      expect(fake.startedCount, 1, reason: 'second action must wait');
      expect(outbound, isEmpty);

      hold1.complete();
      await _settle();
      expect(fake.startedCount, 2);
      expect(outbound, hasLength(1));

      hold2.complete();
      await _settle();
      expect(outbound, hasLength(2));
      expect((outbound[0] as WsActionResponse).correlationId, 'c1');
      expect((outbound[1] as WsActionResponse).correlationId, 'c2');

      await dispatcher.stop();
      await inbound.close();
    });

    test('cross-device actions execute concurrently', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final hold1 = Completer<void>();
      final hold2 = Completer<void>();
      final a1 = _SlowFake(holds: [hold1.future]);
      final a2 = _SlowFake(holds: [hold2.future]);

      final reg = ActionRegistry()
        ..register('Slow', (rt, p) async {
          await (rt as _SlowFake).execute();
          return null;
        });
      final dispatcher = NodeDispatcher(
        actionRegistry: reg,
        queryRegistry: QueryRegistry(),
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: {'sim-A1': a1, 'sim-A2': a2},
      );
      await dispatcher.start();

      inbound.add(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'Slow',
          params: const {},
        ),
      );
      inbound.add(
        WsActionRequest(
          correlationId: 'c2',
          targetDeviceId: 'sim-A2',
          kind: 'Slow',
          params: const {},
        ),
      );
      await _settle();
      expect(a1.startedCount, 1);
      expect(a2.startedCount, 1, reason: 'cross-device must not block');

      hold1.complete();
      hold2.complete();
      await _settle();
      expect(outbound, hasLength(2));

      await dispatcher.stop();
      await inbound.close();
    });

    test('queries to the same device serialise behind actions', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final hold = Completer<void>();
      final fake = _SlowFake(holds: [hold.future]);

      final actionReg = ActionRegistry()
        ..register('Slow', (rt, p) async {
          await (rt as _SlowFake).execute();
          return null;
        });
      final queryReg = QueryRegistry()
        ..register('Ping', (rt, p) async => const {'ok': true});

      final dispatcher = NodeDispatcher(
        actionRegistry: actionReg,
        queryRegistry: queryReg,
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: {'sim-A1': fake},
      );
      await dispatcher.start();

      inbound.add(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'Slow',
          params: const {},
        ),
      );
      inbound.add(
        WsQueryRequest(
          correlationId: 'q1',
          targetDeviceId: 'sim-A1',
          kind: 'Ping',
          params: const {},
        ),
      );

      await _settle();
      expect(outbound, isEmpty, reason: 'query must wait for the action');

      hold.complete();
      await _settle();
      expect(outbound, hasLength(2));
      expect((outbound[0] as WsActionResponse).correlationId, 'c1');
      expect((outbound[1] as WsQueryResponse).correlationId, 'q1');

      await dispatcher.stop();
      await inbound.close();
    });
  });

  group('NodeDispatcher — late registration', () {
    test('registerRuntime makes a new device routable mid-run', () async {
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      final actionReg = ActionRegistry();
      registerV1ActionHandlers(actionReg);
      final dispatcher = NodeDispatcher(
        actionRegistry: actionReg,
        queryRegistry: QueryRegistry(),
        inbound: inbound.stream,
        outbound: outbound.add,
        runtimes: {},
      );
      await dispatcher.start();

      // Before registration: missing.
      inbound.add(
        WsActionRequest(
          correlationId: 'c0',
          targetDeviceId: 'sim-A2',
          kind: 'CreatePatient',
          params: const {'first_name': 'X'},
        ),
      );
      await _settle();
      expect((outbound[0] as WsActionResponse).error!.code, 'device_not_found');

      // Register late and try again.
      final fake = FakeRuntimeFacade();
      dispatcher.registerRuntime('sim-A2', fake);
      inbound.add(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A2',
          kind: 'CreatePatient',
          params: const {'first_name': 'Y'},
        ),
      );
      await _settle();
      expect((outbound[1] as WsActionResponse).ok, isTrue);

      // Unregister: routes back to device_not_found.
      dispatcher.unregisterRuntime('sim-A2');
      inbound.add(
        WsActionRequest(
          correlationId: 'c2',
          targetDeviceId: 'sim-A2',
          kind: 'CreatePatient',
          params: const {'first_name': 'Z'},
        ),
      );
      await _settle();
      expect((outbound[2] as WsActionResponse).error!.code, 'device_not_found');

      await dispatcher.stop();
      await inbound.close();
    });
  });
}

/// Pump microtasks/timers a few times so any chained `Future`s settle.
Future<void> _settle() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _SlowFake extends FakeRuntimeFacade {
  _SlowFake({required this.holds});

  /// Pop one hold per `execute()` invocation; if exhausted, completes
  /// immediately so the queue can drain in tests that only assert
  /// startup ordering.
  final List<Future<void>> holds;
  int startedCount = 0;

  Future<void> execute() async {
    startedCount++;
    if (holds.isNotEmpty) {
      await holds.removeAt(0);
    }
  }
}
