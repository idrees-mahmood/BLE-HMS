abstract class UartPort {
  Future<void> write(String line);
  Future<void> close();
}

class UartDispatcher {
  final UartPort port;
  UartDispatcher({required this.port});

  Future<void> testBegin({required String testId, required String step}) =>
      port.write('TEST_BEGIN test_id=$testId step=$step\n');

  Future<void> testStep(String step) =>
      port.write('TEST_STEP step=$step\n');

  Future<void> testEnd() => port.write('TEST_END\n');
}
