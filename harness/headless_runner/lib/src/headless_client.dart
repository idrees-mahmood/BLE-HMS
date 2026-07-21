import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_shared/shared.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'scenario_timeline.dart';
import 'synthetic_emitter.dart';

class HeadlessClient {
  final String site;
  final String url;
  final String token;
  final int simSlots;

  WebSocketChannel? _ch;
  bool _connected = false;
  int? _clockOffsetMs;
  SyntheticEmitter? _emitter;

  HeadlessClient({
    required this.site,
    required this.url,
    required this.token,
    this.simSlots = 1,
  });

  bool get isConnected => _connected;
  int? get clockOffsetMs => _clockOffsetMs;

  Future<void> connectAndRegister() async {
    final uri = Uri.parse(url);
    final ch = WebSocketChannel.connect(uri);
    await ch.ready;
    _ch = ch;
    _connected = true;
    _log('connected to $url');

    ch.stream.listen(
      (frame) async {
        final raw = frame is String ? frame : utf8.decode(frame as List<int>);
        try {
          final json = jsonDecode(raw) as Map<String, Object?>;
          final msg = WsMessage.fromJson(json);
          await _onMessage(msg);
        } catch (e) {
          _log('bad frame: $e');
        }
      },
      onDone: () {
        _connected = false;
        _log('connection closed');
      },
      onError: (e) {
        _connected = false;
        _log('connection error: $e');
      },
    );

    final localSendTime = DateTime.now().millisecondsSinceEpoch;
    _send(WsRegister(
      site: site,
      simSlots: simSlots,
      attachedPhones: const [],
      token: token,
      localTimeMs: localSendTime,
    ));
    _log('sent register (site=$site, simSlots=$simSlots)');
  }

  Future<void> _onMessage(WsMessage msg) async {
    switch (msg) {
      case WsRegisterAck(:final clientSendTimeMs, :final serverRecvTimeMs):
        final laptopRecv = DateTime.now().millisecondsSinceEpoch;
        final rtt = laptopRecv - clientSendTimeMs;
        _clockOffsetMs = serverRecvTimeMs - (clientSendTimeMs + rtt ~/ 2);
        _log('register ack — clock skew: ${_clockOffsetMs}ms');

      case WsPrepare(:final testId, :final assignments):
        _log('prepare for $testId (${assignments.length} roles)');
        final devices = <DeviceStatus>[];
        for (var i = 0; i < simSlots; i++) {
          devices.add(DeviceStatus(
            kind: 'sim',
            deviceId: 'sim-$site-${i + 1}',
            state: DeviceState.present,
          ));
        }
        _send(WsPrepareResult(
          testId: testId,
          ok: true,
          devices: devices,
          errors: const [],
        ));
        _log('sent prepare_result ok=true');

      case WsBegin(:final testId, :final anchorWallTimeMs, :final topology):
        _log('BEGIN $testId (topology=${topology.name}, anchor=$anchorWallTimeMs)');

        ScenarioTimeline? timeline;
        final scenarioId = _extractScenarioId(testId);
        if (scenarioId != null) {
          try {
            final httpBase = url
                .replaceFirst('ws://', 'http://')
                .replaceFirst('wss://', 'https://');
            timeline = await ScenarioTimeline.fetch(
              directorBaseUrl: httpBase,
              token: token,
              scenarioId: scenarioId,
            );
            if (timeline != null) {
              _log('loaded timeline for $scenarioId '
                  '(${timeline.steps.length} steps, '
                  '${timeline.durationSeconds}s)');
            }
          } catch (e) {
            _log('timeline fetch failed: $e (using generic emitter)');
          }
        }

        _emitter = SyntheticEmitter(
          site: site,
          simSlots: simSlots,
          testId: testId,
          clockOffsetMs: _clockOffsetMs ?? 0,
          anchorWallTimeMs: anchorWallTimeMs,
          onBatch: (events) => _send(WsEventBatch(events: events)),
          onStepTransition: (step) => _log('step -> $step'),
          timeline: timeline,
        );
        _emitter!.start();

      case WsStep(:final testId, :final step):
        _log('STEP $testId → $step');
        _emitter?.onStep(step);

      case WsEnd(:final testId, :final aborted):
        _log('END $testId (aborted=$aborted)');
        _emitter?.stop();
        _emitter = null;

      case WsAbort(:final testId, :final reason):
        _log('ABORT $testId: $reason');
        _emitter?.stop();
        _emitter = null;
        _send(WsEnd(testId: testId, aborted: true, abortReason: reason));

      default:
        _log('ignored ${msg.runtimeType}');
    }
  }

  void _send(WsMessage msg) {
    if (!_connected || _ch == null) return;
    _ch!.sink.add(jsonEncode(msg.toJson()));
  }

  void _log(String message) {
    final ts = DateTime.now().toIso8601String().substring(11, 23);
    stderr.writeln('[$ts] site-$site: $message');
  }

  Future<void> dispose() async {
    _emitter?.stop();
    _connected = false;
    await _ch?.sink.close();
    _ch = null;
  }

  static String? _extractScenarioId(String testId) {
    final parts = testId.split('-');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].length == 4 && parts[i].startsWith('20')) {
        return parts.sublist(0, i).join('-');
      }
    }
    return null;
  }
}
