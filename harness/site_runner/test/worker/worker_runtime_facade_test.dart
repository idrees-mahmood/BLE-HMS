// harness/site_runner/test/worker/worker_runtime_facade_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_codec.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/worker/worker_handle.dart';
import 'package:harness_site_runner/src/worker/worker_runtime_facade.dart';

void main() {
  group('WorkerRuntimeFacade', () {
    late StreamController<String> stdoutCtrl;
    late StreamController<List<int>> stdinCtrl;
    late List<IpcMessage> stdinSeen;
    late Completer<int> exitCompleter;
    late WorkerHandle handle;
    late WorkerRuntimeFacade facade;

    setUp(() {
      stdoutCtrl = StreamController<String>();
      stdinCtrl = StreamController<List<int>>();
      stdinSeen = [];
      stdinCtrl.stream.listen((bytes) {
        final line =
            String.fromCharCodes(bytes).replaceAll('\n', '').trim();
        if (line.isEmpty) return;
        stdinSeen.add(IpcMessage.fromJson(
            (jsonDecode(line) as Map).cast<String, Object?>()));
      });
      exitCompleter = Completer<int>();
      handle = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: stdoutCtrl.stream,
        stderrLines: const Stream.empty(),
        stdinSink: stdinCtrl.sink,
        exitCode: exitCompleter.future,
        kill: () => true,
      );
      facade = WorkerRuntimeFacade(
        roleId: 1,
        deviceId: 'sim-A-1',
        handle: handle,
        newCorrelationId: () => 'c-fixed',
      );
      // Signal ready so any internal waits resolve.
      stdoutCtrl.add(encodeIpcMessage(const ReadyResp()));
    });

    tearDown(() async {
      if (!exitCompleter.isCompleted) exitCompleter.complete(0);
      await stdoutCtrl.close();
      await stdinCtrl.close();
    });

    test('createPatient forwards as ActionCmd', () async {
      final fut = facade.createPatient(
        patientId: 'P1', firstName: 'A', lastName: 'Z');
      await Future<void>.delayed(Duration.zero);
      // Wrote a HelloCmd already? No — Hello is sent from
      // WorkerSpawner, not from the facade. The facade's first write
      // is the ActionCmd.
      final cmd = stdinSeen.whereType<ActionCmd>().single;
      expect(cmd.kind, 'CreatePatient');
      expect(cmd.params['patient_id'], 'P1');
      expect(cmd.params['first_name'], 'A');
      expect(cmd.params['last_name'], 'Z');

      // Simulate worker reply.
      stdoutCtrl.add(encodeIpcMessage(const ActionResp(
        correlationId: 'c-fixed', ok: true)));
      await fut;
    });

    test('listPatients forwards as QueryCmd and returns rows', () async {
      final fut = facade.listPatients();
      await Future<void>.delayed(Duration.zero);
      final cmd = stdinSeen.whereType<QueryCmd>().single;
      expect(cmd.kind, 'ListPatients');

      stdoutCtrl.add(encodeIpcMessage(const QueryResp(
        correlationId: 'c-fixed', ok: true,
        result: {'rows': [{'patient_id': 'P1', 'first_name': 'Alice'}]})));
      final rows = await fut;
      expect(rows, hasLength(1));
      expect(rows.single['patient_id'], 'P1');
    });

    test('action error propagates as StateError', () async {
      final fut = facade.editPatient('P1', firstName: 'B');
      await Future<void>.delayed(Duration.zero);
      stdoutCtrl.add(encodeIpcMessage(const ActionResp(
        correlationId: 'c-fixed', ok: false,
        errorCode: 'handler_error', errorMessage: 'patient not found')));
      expect(fut, throwsA(isA<StateError>()));
    });

    test('forceFlush extends ipc timeout to maxWait + padding', () async {
      // Build a fresh handle with a very short default ipcTimeout (50ms).
      // Without the per-call override, forceFlush(maxWait: 200ms) would
      // TimeoutException after 50ms — before we even emit the reply.
      final freshStdout = StreamController<String>();
      final freshStdin = StreamController<List<int>>();
      // Add a no-op listener on freshStdin so add() doesn't throw on a
      // non-broadcast controller with no subscriber.
      freshStdin.stream.listen((_) {});
      final freshExit = Completer<int>();
      addTearDown(() async {
        if (!freshExit.isCompleted) freshExit.complete(0);
        await freshStdout.close();
        await freshStdin.close();
      });

      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-2',
        stdoutLines: freshStdout.stream,
        stderrLines: const Stream.empty(),
        stdinSink: freshStdin.sink,
        exitCode: freshExit.future,
        kill: () => true,
        ipcTimeout: const Duration(milliseconds: 50),
      );
      final f = WorkerRuntimeFacade(
        roleId: 2,
        deviceId: 'sim-A-2',
        handle: h,
        newCorrelationId: () => 'c-flush',
      );

      // maxWait 200ms > ipcTimeout 50ms.  Per-call override must be used.
      final fut = f.forceFlush(maxWait: const Duration(milliseconds: 200));

      // Yield to the event loop so the ActionCmd is sent, then emit the
      // reply — still well within the padded timeout (200 + 5000 ms) but
      // past the 50ms default ipcTimeout.
      await Future<void>.delayed(Duration.zero);
      freshStdout.add(
          encodeIpcMessage(const ActionResp(correlationId: 'c-flush', ok: true)));

      // Should resolve without TimeoutException.
      await fut;
    });
  });
}
