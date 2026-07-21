import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/control/adb_dispatcher.dart';
import 'package:harness_site_runner/src/control/test_mode_dispatcher.dart';
import 'package:harness_site_runner/src/control/uart_dispatcher.dart';

/// Captures every line that would have gone over UART. Same shape as
/// MockUartPort in uart_dispatcher_test.dart — duplicated to keep the
/// tests self-contained.
class _RecordingUartPort implements UartPort {
  final lines = <String>[];
  @override
  Future<void> write(String line) async => lines.add(line);
  @override
  Future<void> close() async {}
}

/// AdbDispatcher subclass that records calls instead of POSTing. The
/// real AdbDispatcher's `client.close()` is fine to skip in tests.
class _RecordingAdbDispatcher extends AdbDispatcher {
  final List<String> calls = [];
  _RecordingAdbDispatcher() : super(baseUrl: 'http://unused.invalid');

  @override
  Future<void> testBegin({required String testId, required String step}) async {
    calls.add('begin $testId/$step');
  }

  @override
  Future<void> testStep(String step) async {
    calls.add('step $step');
  }

  @override
  Future<void> testEnd() async {
    calls.add('end');
  }
}

/// Records broadcast-target invocations.
class _RecordingTarget implements TestModeBroadcastTarget {
  final List<String> calls = [];
  @override
  Future<void> testBegin({required String testId, required String step}) async {
    calls.add('begin $testId/$step');
  }

  @override
  Future<void> testStep(String step) async {
    calls.add('step $step');
  }

  @override
  Future<void> testEnd() async {
    calls.add('end');
  }
}

void main() {
  test('begin fans out to UART + phones + sim endpoints', () async {
    final port = _RecordingUartPort();
    final uart = UartDispatcher(port: port);
    final phone1 = _RecordingAdbDispatcher();
    final phone2 = _RecordingAdbDispatcher();
    final sim1 = _RecordingTarget();
    final sim2 = _RecordingTarget();

    final d = TestModeDispatcher(
      esp32Uart: uart,
      phones: [phone1, phone2],
      simEndpoints: [sim1, sim2],
    );

    await d.begin(testId: 't1', step: 'setup');

    expect(port.lines, ['TEST_BEGIN test_id=t1 step=setup\n']);
    expect(phone1.calls, ['begin t1/setup']);
    expect(phone2.calls, ['begin t1/setup']);
    expect(sim1.calls, ['begin t1/setup']);
    expect(sim2.calls, ['begin t1/setup']);
  });

  test('step fans out to UART + phones + sim endpoints', () async {
    final port = _RecordingUartPort();
    final uart = UartDispatcher(port: port);
    final phone = _RecordingAdbDispatcher();
    final sim = _RecordingTarget();

    final d = TestModeDispatcher(
      esp32Uart: uart,
      phones: [phone],
      simEndpoints: [sim],
    );

    await d.step('T+5s');

    expect(port.lines, ['TEST_STEP step=T+5s\n']);
    expect(phone.calls, ['step T+5s']);
    expect(sim.calls, ['step T+5s']);
  });

  test('end fans out to UART + phones + sim endpoints', () async {
    final port = _RecordingUartPort();
    final uart = UartDispatcher(port: port);
    final phone = _RecordingAdbDispatcher();
    final sim = _RecordingTarget();

    final d = TestModeDispatcher(
      esp32Uart: uart,
      phones: [phone],
      simEndpoints: [sim],
    );

    await d.end();

    expect(port.lines, ['TEST_END\n']);
    expect(phone.calls, ['end']);
    expect(sim.calls, ['end']);
  });
}
