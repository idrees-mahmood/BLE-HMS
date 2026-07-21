import 'adb_dispatcher.dart';
import 'uart_dispatcher.dart';

/// Minimal interface satisfied by the in-process `TestModeService`
/// (mobile-app mobile test-mode dispatch) and any other flavour that wants to
/// participate in the local test-mode broadcast — e.g. a simulated
/// phone running inside the site-runner process.
///
/// Symmetric with `UartDispatcher` and `AdbDispatcher` so all three
/// channels can be fanned out uniformly by `TestModeDispatcher`.
abstract class TestModeBroadcastTarget {
  Future<void> testBegin({required String testId, required String step});
  Future<void> testStep(String step);
  Future<void> testEnd();
}

/// Composes the three local control planes — UART (laptop ↔ ESP32),
/// ADB-tunnelled HTTP (laptop ↔ phones), and in-process method calls
/// (laptop ↔ sim endpoints) — behind a single BEGIN/STEP/END API.
///
/// Phase 5's WebSocket BEGIN/STEP/END handler calls into this; the
/// dispatcher is the home for "the test_id changed, tell every
/// device kind co-located on this site".
class TestModeDispatcher {
  final UartDispatcher? esp32Uart;
  final List<AdbDispatcher> phones;
  final List<TestModeBroadcastTarget> simEndpoints;

  TestModeDispatcher({
    this.esp32Uart,
    this.phones = const [],
    this.simEndpoints = const [],
  });

  Future<void> begin({required String testId, required String step}) async {
    await Future.wait([
      if (esp32Uart != null) esp32Uart!.testBegin(testId: testId, step: step),
      ...phones.map((p) => p.testBegin(testId: testId, step: step)),
      ...simEndpoints.map((s) => s.testBegin(testId: testId, step: step)),
    ]);
  }

  Future<void> step(String step) async {
    await Future.wait([
      if (esp32Uart != null) esp32Uart!.testStep(step),
      ...phones.map((p) => p.testStep(step)),
      ...simEndpoints.map((s) => s.testStep(step)),
    ]);
  }

  Future<void> end() async {
    await Future.wait([
      if (esp32Uart != null) esp32Uart!.testEnd(),
      ...phones.map((p) => p.testEnd()),
      ...simEndpoints.map((s) => s.testEnd()),
    ]);
  }
}
