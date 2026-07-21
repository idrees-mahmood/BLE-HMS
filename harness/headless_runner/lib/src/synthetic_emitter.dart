import 'dart:async';

import 'package:harness_shared/shared.dart';

import 'scenario_timeline.dart';

class SyntheticEmitter {
  final String site;
  final int simSlots;
  final String testId;
  final int clockOffsetMs;
  final int anchorWallTimeMs;
  final void Function(List<Event>) onBatch;
  final void Function(String step)? onStepTransition;
  final ScenarioTimeline? timeline;

  Timer? _tickTimer;
  final List<Timer> _stepTimers = [];
  int _lamport = 0;
  int _tick = 0;
  String _currentStep = 'setup';
  final int _startMono = DateTime.now().microsecondsSinceEpoch;

  SyntheticEmitter({
    required this.site,
    required this.simSlots,
    required this.testId,
    required this.clockOffsetMs,
    required this.anchorWallTimeMs,
    required this.onBatch,
    this.onStepTransition,
    this.timeline,
  });

  void start() {
    _emitForAllSlots(EventType.peerConnect, {'peer': 'esp32-mesh-node'});

    if (timeline != null) {
      _scheduleTimelineSteps();
    }

    _tickTimer = Timer.periodic(const Duration(seconds: 2), (_) => _onTick());
  }

  void _scheduleTimelineSteps() {
    final tl = timeline!;
    for (final step in tl.steps) {
      final delay = Duration(seconds: step.atSeconds);
      _stepTimers.add(Timer(delay, () {
        _currentStep = 'T+${step.atSeconds}s ${step.name}';
        onStepTransition?.call(_currentStep);
        _emitForAllSlots(EventType.testStep, {
          'step': _currentStep,
          'action': step.action,
        });

        if (step.action.contains('create') || step.action == 'CreatePatient') {
          final roleSlot = (step.roleId ?? 1) - 1;
          final deviceId = 'sim-$site-${(roleSlot % simSlots) + 1}';
          _emit(deviceId, (roleSlot % simSlots) + 1, EventType.localWrite, {
            'table': 'patient',
            'op': 'insert',
            'row_id': 'P-${_lamport}',
          });
        } else if (step.action.contains('partition') ||
            step.action.contains('Partition')) {
          _emitForAllSlots(EventType.faultInjected, {
            'kind': 'partition',
            'at_seconds': step.atSeconds,
          });
        }
      }));
    }

    _stepTimers.add(Timer(Duration(seconds: tl.durationSeconds), () {
      _currentStep = 'teardown';
      onStepTransition?.call(_currentStep);
    }));
  }

  void onStep(String step) {
    _currentStep = step;
    _emitForAllSlots(EventType.testStep, {'step': step});
  }

  void stop() {
    _tickTimer?.cancel();
    _tickTimer = null;
    for (final t in _stepTimers) {
      t.cancel();
    }
    _stepTimers.clear();
    _emitForAllSlots(EventType.peerDisconnect, {'peer': 'esp32-mesh-node'});
  }

  void _onTick() {
    _tick++;
    if (_tick % 3 == 0) {
      _emitForAllSlots(EventType.digestAnnounced, {
        'table': 'patient',
        'root_hash': 'abcd${_tick.toRadixString(16)}',
      });
    } else {
      final slot = (_tick % simSlots);
      final deviceId = 'sim-$site-${slot + 1}';
      _emit(deviceId, slot + 1, EventType.dataUpdateSent, {
        'table': 'patient',
        'row_id': 'P${_tick}',
        'op': _tick.isEven ? 'insert' : 'update',
      });
    }
  }

  void _emitForAllSlots(EventType type, Map<String, Object?> payload) {
    final events = <Event>[];
    for (var i = 0; i < simSlots; i++) {
      events.add(_makeEvent('sim-$site-${i + 1}', i + 1, type, payload));
    }
    onBatch(events);
  }

  void _emit(String deviceId, int role, EventType type, Map<String, Object?> payload) {
    onBatch([_makeEvent(deviceId, role, type, payload)]);
  }

  Event _makeEvent(String deviceId, int role, EventType type, Map<String, Object?> payload) {
    _lamport++;
    final now = DateTime.now();
    return Event(
      testId: testId,
      scenarioStep: _currentStep,
      site: site,
      role: role,
      deviceId: deviceId,
      deviceKind: DeviceKind.sim,
      wallTimeMs: now.millisecondsSinceEpoch + clockOffsetMs,
      monotonicUs: now.microsecondsSinceEpoch - _startMono,
      lamport: _lamport,
      eventType: type,
      payload: payload,
    );
  }
}
