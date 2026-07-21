/// site-runner lifecycle — verifies the SiteRunner translates inbound
/// `WsBegin` / `WsStep` / `WsEnd` frames from the director into the
/// matching [TestModeDispatcher] calls so the local UART / ADB / sim
/// targets all see the same broadcast.
///
/// The dispatcher is exercised via a small recording subclass — full
/// fan-out behaviour is already covered by
/// `control/test_mode_dispatcher_test.dart`, so here we only assert
/// the call edge between SiteRunner._onIncoming and the dispatcher.
///
/// We drive `_onIncoming` through the visible-for-testing
/// [SiteRunner.handleIncomingForTest] hook rather than spinning up a
/// full BLE stack — the inbound stream wiring is already covered by
/// `ws_client_test.dart`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/ble/mock_ble_adapter.dart';
import 'package:harness_site_runner/src/control/test_mode_dispatcher.dart';
import 'package:harness_site_runner/src/runner.dart';
import 'package:harness_site_runner/src/site_config.dart';

/// Captures every begin/step/end call without performing any I/O.
/// Subclasses [TestModeDispatcher] (rather than `implements`) so we
/// inherit all field defaults — only the three RPCs are interesting
/// to the test.
class _RecordingDispatcher extends TestModeDispatcher {
  final List<String> calls = [];

  _RecordingDispatcher() : super();

  @override
  Future<void> begin({required String testId, required String step}) async {
    calls.add('begin $testId/$step');
  }

  @override
  Future<void> step(String step) async {
    calls.add('step $step');
  }

  @override
  Future<void> end() async {
    calls.add('end');
  }
}

SiteRunner _makeRunner({TestModeDispatcher? dispatcher}) {
  final cfg = SiteConfig.parseYaml('''
site: A
sim_slots: 0
home_pc:
  url: ws://127.0.0.1:0/
  token: t
''');
  return SiteRunner(
    config: cfg,
    adapterFactory: MockBleAdapter.new,
    testModeDispatcher: dispatcher,
  );
}

void main() {
  group('SiteRunner inbound BEGIN/STEP/END', () {
    test('WsBegin → TestModeDispatcher.begin called with testId + setup step',
        () async {
      final dispatcher = _RecordingDispatcher();
      final runner = _makeRunner(dispatcher: dispatcher);

      await runner.handleIncomingForTest(
        WsBegin(testId: 't9', anchorWallTimeMs: 1700000000000),
      );

      expect(dispatcher.calls, ['begin t9/setup']);
    });

    test('WsStep → TestModeDispatcher.step called with step label', () async {
      final dispatcher = _RecordingDispatcher();
      final runner = _makeRunner(dispatcher: dispatcher);

      await runner.handleIncomingForTest(
        WsStep(testId: 't9', step: 'T+5s'),
      );

      expect(dispatcher.calls, ['step T+5s']);
    });

    test('WsEnd → TestModeDispatcher.end called', () async {
      final dispatcher = _RecordingDispatcher();
      final runner = _makeRunner(dispatcher: dispatcher);

      await runner.handleIncomingForTest(WsEnd(testId: 't9'));

      expect(dispatcher.calls, ['end']);
    });

    test('WsAbort → TestModeDispatcher.end called (with abort context)',
        () async {
      // The runner's abort handler also echoes a `WsEnd { aborted: true }`
      // upstream, but that round-trip is not visible without standing up
      // a real WsClient. Here we pin the local-dispatcher half: receiving
      // a WsAbort still routes through the same end() teardown so the
      // attached devices (UART/ADB) see a consistent END.
      final dispatcher = _RecordingDispatcher();
      final runner = _makeRunner(dispatcher: dispatcher);

      await runner.handleIncomingForTest(
        WsAbort(testId: 't9', reason: 'operator cancelled'),
      );

      expect(dispatcher.calls, ['end']);
    });

    test('WsAbort without a TestModeDispatcher is a safe no-op', () async {
      // Some site_runner deployments don't wire a dispatcher (e.g. WS-
      // only test rigs). An inbound WsAbort must not crash there — the
      // graceful end semantics already match.
      final runner = _makeRunner(); // no dispatcher
      await runner.handleIncomingForTest(
        WsAbort(testId: 't9', reason: 'no-op test'),
      );
    });
  });
}
