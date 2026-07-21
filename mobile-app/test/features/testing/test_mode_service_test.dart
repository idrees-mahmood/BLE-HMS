import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';

void main() {
  test('begin / step / end transitions', () {
    final tm = TestModeService();
    expect(tm.isActive, isFalse);
    tm.begin(testId: 't1', step: 'setup');
    expect(tm.testId, 't1');
    expect(tm.step, 'setup');
    expect(tm.isActive, isTrue);
    tm.updateStep('T+5s');
    expect(tm.step, 'T+5s');
    tm.end();
    expect(tm.isActive, isFalse);
    expect(tm.testId, '');
  });
}
