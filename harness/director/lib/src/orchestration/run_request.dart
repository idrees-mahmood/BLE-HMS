import 'package:harness_shared/shared.dart' show RunTopology;

/// Operator-facing run launch request. Deserialised from the
/// `POST /api/runs` JSON body and consumed by `RunCoordinator.launch`.
///
/// `idempotencyKey` lets the dashboard's Run button protect
/// itself against double-clicks and retry-button impatience: the
/// server caches the last N successful launches and returns the
/// existing 202 response for a duplicate key.
class RunRequest {
  final String scenarioId;
  final RunTopology topology;
  final String? idempotencyKey;

  const RunRequest({
    required this.scenarioId,
    required this.topology,
    this.idempotencyKey,
  });

  /// Parse from a `Map<String, Object?>` (already-decoded JSON body).
  /// Throws `FormatException` with a specific message for each
  /// required-field violation so the `POST /api/runs` route can map
  /// straight to a `400 Bad Request` with the error verbatim.
  factory RunRequest.fromJson(Map<String, Object?> json) {
    final scenarioId = json['scenario_id'];
    if (scenarioId is! String || scenarioId.isEmpty) {
      throw const FormatException(
        'RunRequest: scenario_id is required and must be a non-empty string',
      );
    }
    final topologyRaw = json['topology'];
    if (topologyRaw is! String || topologyRaw.isEmpty) {
      throw const FormatException(
        'RunRequest: topology is required and must be a non-empty string',
      );
    }
    final RunTopology topology;
    try {
      topology = RunTopology.fromWire(topologyRaw);
    } catch (e) {
      throw FormatException(
        'RunRequest: topology "$topologyRaw" is not a valid RunTopology (${e.toString()})',
      );
    }
    final idempotencyKey = json['idempotency_key'];
    if (idempotencyKey != null) {
      if (idempotencyKey is! String) {
        throw const FormatException(
          'RunRequest: idempotency_key, when present, must be a string',
        );
      }
      if (idempotencyKey.isEmpty) {
        throw const FormatException(
          'RunRequest: idempotency_key, when present, must be non-empty',
        );
      }
    }
    return RunRequest(
      scenarioId: scenarioId,
      topology: topology,
      idempotencyKey: idempotencyKey as String?,
    );
  }

  Map<String, Object?> toJson() => {
        'scenario_id': scenarioId,
        'topology': topology.name,
        if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      };

  @override
  bool operator ==(Object other) =>
      other is RunRequest &&
      other.scenarioId == scenarioId &&
      other.topology == topology &&
      other.idempotencyKey == idempotencyKey;

  @override
  int get hashCode => Object.hash(scenarioId, topology, idempotencyKey);

  @override
  String toString() =>
      'RunRequest(scenario_id: $scenarioId, topology: ${topology.name}, '
      'idempotency_key: $idempotencyKey)';
}
