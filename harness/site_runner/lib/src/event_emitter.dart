// harness/site_runner/lib/src/event_emitter.dart
import 'package:harness_shared/shared.dart';

/// Builds canonical [Event]s from current run state and emits them via
/// a sink. The site runner threads one [EventEmitter] per simulated
/// endpoint, plus one for site-infrastructure events (no role).
///
/// Pre-test (no [updateRun] yet) emits are tagged with a sentinel
/// `test_id` so they never silently mis-attribute to a real test.
class EventEmitter {
  final String site;
  final String deviceId;
  final DeviceKind deviceKind;
  final void Function(Event) sink;

  String _testId = '_pretest';
  String? _step;
  int? _role;

  EventEmitter({
    required this.site,
    required this.deviceId,
    required this.deviceKind,
    required this.sink,
  });

  /// Update the current run-tagging state. Called when the home PC
  /// issues BEGIN / STEP / END (Phase 5 wires the trigger; for now,
  /// callers invoke directly).
  void updateRun({required String testId, String? step, int? role}) {
    _testId = testId;
    _step = step;
    _role = role;
  }

  /// Build and emit one event with the current envelope state.
  void emit({
    required EventType eventType,
    required int lamport,
    required Map<String, Object?> payload,
  }) {
    sink(Event(
      testId: _testId,
      scenarioStep: _step,
      site: site,
      role: _role,
      deviceId: deviceId,
      deviceKind: deviceKind,
      wallTimeMs: wallTimeMs(),
      monotonicUs: monotonicUs(),
      lamport: lamport,
      eventType: eventType,
      payload: payload,
    ));
  }
}
