import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/control/uart_dispatcher.dart';

class MockUartPort implements UartPort {
  final lines = <String>[];
  @override Future<void> write(String line) async => lines.add(line);
  @override Future<void> close() async {}
}

void main() {
  test('dispatches TEST_BEGIN', () async {
    final port = MockUartPort();
    final d = UartDispatcher(port: port);
    await d.testBegin(testId: 't1', step: 'setup');
    expect(port.lines, ['TEST_BEGIN test_id=t1 step=setup\n']);
  });

  test('dispatches TEST_STEP', () async {
    final port = MockUartPort();
    final d = UartDispatcher(port: port);
    await d.testStep('T+5s');
    expect(port.lines, ['TEST_STEP step=T+5s\n']);
  });

  test('dispatches TEST_END', () async {
    final port = MockUartPort();
    final d = UartDispatcher(port: port);
    await d.testEnd();
    expect(port.lines, ['TEST_END\n']);
  });
}
