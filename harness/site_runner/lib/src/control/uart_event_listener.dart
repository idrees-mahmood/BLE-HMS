import 'package:harness_shared/shared.dart';

/// Parses ESP32 EVENT lines coming back over UART into [Event]
/// objects. The firmware-side counterpart is `emitTestEvent` in
/// `embedded/ESP32-Mesh-Node/src/main.cpp`, which prints lines of the
/// form:
///
///   EVENT|test_id=<id>|step=<step>|type=<event_type>|<extra>
///
/// where `<extra>` is a pipe-separated list of `key=value` pairs.
///
/// Malformed lines (missing the `type` field, or not starting with the
/// `EVENT|` prefix) are silently dropped — keeps the listener robust
/// against accidental serial debug output mistaken for an event.
class UartEventListener {
  final void Function(Event) sink;
  UartEventListener({required this.sink});

  void onLine(String line) {
    if (!line.startsWith('EVENT|')) return;
    final parts = line.substring(6).split('|');
    final fields = <String, String>{};
    String? type;
    for (final p in parts) {
      final eq = p.indexOf('=');
      if (eq < 0) continue;
      final k = p.substring(0, eq);
      final v = p.substring(eq + 1);
      if (k == 'type') {
        type = v;
      } else {
        fields[k] = v;
      }
    }
    if (type == null) return;
    sink(Event(
      testId: fields['test_id'] ?? '',
      scenarioStep: fields['step'],
      site: fields['site'] ?? '',
      role: null,
      deviceId: fields['device_id'] ?? 'esp32',
      deviceKind: DeviceKind.esp32,
      wallTimeMs: wallTimeMs(),
      monotonicUs: monotonicUs(),
      lamport: int.tryParse(fields['lamport'] ?? '') ?? 0,
      eventType: EventType.fromWire(type),
      payload: Map.unmodifiable(fields),
    ));
  }
}
