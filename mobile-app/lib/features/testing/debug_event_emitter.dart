import 'package:hms_offline/features/testing/test_mode_service.dart';

class DebugEventEmitter {
  final TestModeService service;
  final void Function(Map<String, Object?> event) sink;
  DebugEventEmitter({required this.service, required this.sink});

  void emit({
    required String eventType,
    required int lamport,
    required Map<String, Object?> payload,
  }) {
    if (!service.isActive) return;
    sink({
      'test_id': service.testId,
      'scenario_step': service.step,
      'event_type': eventType,
      'lamport': lamport,
      'payload': payload,
      'wall_time_ms': DateTime.now().millisecondsSinceEpoch,
    });
  }
}
