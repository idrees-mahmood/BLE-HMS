class TestModeService {
  String _testId = '';
  String _step = '';

  String get testId => _testId;
  String get step => _step;
  bool get isActive => _testId.isNotEmpty;

  void begin({required String testId, required String step}) {
    _testId = testId;
    _step = step;
  }
  void updateStep(String step) => _step = step;
  void end() {
    _testId = '';
    _step = '';
  }
}
