import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'package:harness_shared/shared.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'log_buffer.dart';

/// Long-lived WebSocket client to the home-PC director.
///
/// Two operating modes:
///
///   1. **Direct mode** (no [LogBuffer] provided) — Phase 2 behaviour:
///      [emitEvents] writes a single `WsEventBatch` frame straight onto
///      the socket. Used by the simple Phase 1 unit tests.
///
///   2. **Buffered mode** ([LogBuffer] provided) — Phase 5 behaviour:
///      [emitEvents] appends to disk first, then triggers a background
///      drain that ships events to the WS while connected. If the WS is
///      down (or fails mid-flush) the events stay on disk, bounded by
///      the buffer cap. Calling [connectAndRegister] again after a
///      transient failure resumes the drain automatically.
class WsClient {
  final String url;
  final String site;
  final int simSlots;
  final List<String> attachedPhones;
  final String token;

  /// Static fallback list. Used only when [availableEspsProvider] is
  /// null. Kept for backwards compatibility with the constructor that
  /// originally accepted only a static inventory.
  final List<String> availableEsps;

  /// Optional async provider called right before every WsRegister send
  /// (initial connect + every auto-reconnect). Returning a fresh BLE
  /// scan here means a transient first-scan miss (BLE adapter not
  /// warm, ESP not advertising yet) self-heals on the next reconnect
  /// rather than wedging the capacity check to "no ESPs" for the
  /// entire session. Falls back to [availableEsps] if null.
  final Future<List<String>> Function()? availableEspsProvider;

  /// Optional disk-backed buffer. When set, [emitEvents] enqueues to the
  /// buffer rather than sending directly, and a background drain ships
  /// events to the WS while connected.
  final LogBuffer? logBuffer;

  WebSocketChannel? _ch;
  bool _connected = false;
  bool _disposed = false;
  Future<void>? _drainInFlight;

  /// Auto-reconnect backoff schedule (matches TetherSession). After the
  /// last entry, falls back to repeating the final delay indefinitely
  /// until [dispose] is called.
  static const _reconnectSchedule = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 16),
  ];
  int _reconnectAttempt = 0;
  Timer? _reconnectTimer;

  /// Broadcast controller for decoded inbound frames. A broadcast
  /// stream so multiple subscribers (e.g. the SiteRunner plus a test
  /// observer) can listen without contending — and so it survives
  /// across multiple [connectAndRegister] calls.
  final StreamController<WsMessage> _inboundCtrl =
      StreamController<WsMessage>.broadcast();

  /// Stream of every WsMessage received from the director — Begin/Step/
  /// End frames driven by the run coordinator. Frames whose JSON cannot
  /// be parsed as a known WsMessage are silently dropped (the WS itself
  /// stays alive — a stray text frame from a misbehaving server should
  /// not kill an event-emitting laptop).
  Stream<WsMessage> get inbound => _inboundCtrl.stream;

  WsClient({
    required this.url,
    required this.site,
    required this.simSlots,
    required this.attachedPhones,
    required this.token,
    this.availableEsps = const [],
    this.availableEspsProvider,
    this.logBuffer,
  });

  /// True while a WebSocket is connected and has not surfaced an error
  /// or close. Buffered drains short-circuit when this is false.
  bool get isConnected => _connected;

  /// Send an arbitrary `WsMessage` upstream. Used by the SiteRunner to
  /// echo `WsEnd { aborted: true }` after a director-initiated
  /// `WsAbort`, and by future NodeDispatcher work to send action /
  /// query responses. No-ops if the socket isn't connected — callers
  /// that need durability for non-event traffic must serialise + persist
  /// before invoking.
  Future<void> sendMessage(WsMessage msg) async {
    if (!_connected || _ch == null) return;
    _ch!.sink.add(jsonEncode(msg.toJson()));
  }

  /// Estimated wall-clock offset between this laptop and the director,
  /// in milliseconds. Computed on `WsRegisterAck` using the NTP
  /// first-order skew estimate (see `WsRegisterAck` doc-comment).
  /// `null` before the ack arrives or if the director is on a
  /// pre-skew build that doesn't send acks. Callers that bake clock
  /// offsets into event timestamps should treat null as "skew unknown,
  /// assume zero" and surface the unknown state in the run metadata.
  int? get clockOffsetMs => _clockOffsetMs;
  int? _clockOffsetMs;

  Future<void> connectAndRegister() async {
    // Cancel any pending reconnect — caller is taking control.
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final ch = WebSocketChannel.connect(Uri.parse(url));
    await ch.ready;
    _ch = ch;
    _connected = true;
    _reconnectAttempt = 0;
    // Listen for closes / errors so the drain knows when to stop, and
    // forward decoded inbound frames to the broadcast [inbound] stream.
    ch.stream.listen(
      (frame) {
        final raw = frame is String
            ? frame
            : utf8.decode(frame as List<int>);
        try {
          final json = jsonDecode(raw);
          if (json is Map<String, Object?>) {
            final msg = WsMessage.fromJson(json);
            // Clock-skew estimate: intercept WsRegisterAck before
            // forwarding so subscribers (the runner) see the same
            // stream but the skew lands in our local cache.
            if (msg is WsRegisterAck) {
              final laptopRecv = DateTime.now().millisecondsSinceEpoch;
              final rtt = laptopRecv - msg.clientSendTimeMs;
              // NTP first-order: server time at midpoint of send/recv
              // window = clientSendTimeMs + rtt/2. Skew = director's
              // recorded server time minus that estimate.
              _clockOffsetMs =
                  msg.serverRecvTimeMs - (msg.clientSendTimeMs + rtt ~/ 2);
            }
            _inboundCtrl.add(msg);
          }
        } catch (_) {
          // Drop unparseable frames silently — server is misbehaving
          // but the event stream we emit out is independent.
        }
      },
      onDone: () {
        _connected = false;
        _scheduleReconnect();
      },
      onError: (_) {
        _connected = false;
        _scheduleReconnect();
      },
      cancelOnError: true,
    );
    // The sink's done future also resolves when the underlying socket
    // closes (server-initiated or transport-level). Belt-and-braces with
    // the stream listener above — whichever fires first wins.
    unawaited(ch.sink.done.then(
      (_) {
        _connected = false;
        _scheduleReconnect();
      },
      onError: (_) {
        _connected = false;
        _scheduleReconnect();
      },
    ));
    final localSendTime = DateTime.now().millisecondsSinceEpoch;
    // Refresh the ESP list right before sending: a fresh scan on
    // every (re)register heals transient first-scan misses. If the
    // provider throws, fall back to the static list rather than
    // sending nothing.
    List<String> esps = availableEsps;
    if (availableEspsProvider != null) {
      try {
        esps = await availableEspsProvider!();
      } catch (e, st) {
        stderr.writeln(
            '[WsClient $site] availableEspsProvider threw: $e\n$st');
        esps = availableEsps;
      }
    }
    stderr.writeln(
        '[WsClient $site] register: simSlots=$simSlots, '
        'attachedPhones=$attachedPhones, availableEsps=$esps');
    final msg = WsRegister(
      site: site,
      simSlots: simSlots,
      attachedPhones: attachedPhones,
      token: token,
      localTimeMs: localSendTime,
      availableEsps: esps,
    );
    ch.sink.add(jsonEncode(msg.toJson()));
    // If a LogBuffer is wired in, kick a drain — anything left over from
    // a previous (crashed or disconnected) session ships now.
    if (logBuffer != null) {
      // Fire and forget; tests await drainOnce() if they need determinism.
      unawaited(_drain());
    }
  }

  /// Hand a batch of events to the client.
  ///
  /// In direct mode, sends a single `WsEventBatch` frame.
  /// In buffered mode, persists to the [LogBuffer] and triggers a drain.
  Future<void> emitEvents(List<Event> events) async {
    if (logBuffer == null) {
      final ch = _ch;
      if (ch == null) {
        throw StateError('WsClient not connected — call connectAndRegister first');
      }
      final batch = WsEventBatch(events: events);
      ch.sink.add(jsonEncode(batch.toJson()));
      return;
    }
    for (final ev in events) {
      await logBuffer!.enqueue(ev);
    }
    unawaited(_drain());
  }

  /// Run a single drain pass to completion. Useful in tests that want
  /// to assert "everything that could be shipped, has been."
  Future<void> drainOnce() => _drain();

  Future<void> _drain() {
    // Coalesce concurrent drains — a single in-flight pass at a time.
    final existing = _drainInFlight;
    if (existing != null) return existing;
    final fut = _drainImpl().whenComplete(() {
      _drainInFlight = null;
    });
    _drainInFlight = fut;
    return fut;
  }

  Future<void> _drainImpl() async {
    final buf = logBuffer;
    if (buf == null) return;
    if (!_connected) return;
    await buf.flush((batch) async {
      final ch = _ch;
      if (ch == null || !_connected) return false;
      try {
        final frame = WsEventBatch(events: batch);
        ch.sink.add(jsonEncode(frame.toJson()));
        return true;
      } catch (_) {
        return false;
      }
    });
  }

  /// Schedule an auto-reconnect attempt. Idempotent — coalesces multiple
  /// disconnect signals (stream onDone + onError + sink.done can all fire
  /// for the same drop) into a single pending timer. Backs off via
  /// `_reconnectSchedule`; stops trying once [dispose] is called.
  void _scheduleReconnect() {
    if (_disposed) return;
    if (_reconnectTimer != null) return;
    final delay = _reconnectAttempt < _reconnectSchedule.length
        ? _reconnectSchedule[_reconnectAttempt]
        : _reconnectSchedule.last;
    _reconnectAttempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_disposed) return;
      // Fire-and-forget; if connectAndRegister throws, onDone/onError
      // fires on the new socket and we schedule another attempt.
      connectAndRegister().catchError((_) {
        _scheduleReconnect();
      });
    });
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connected = false;
    await _ch?.sink.close();
    _ch = null;
    if (!_inboundCtrl.isClosed) {
      await _inboundCtrl.close();
    }
  }
}
