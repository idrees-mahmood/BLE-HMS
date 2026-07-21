/// Canonical enumeration of every kind of event the harness records.
/// Wire values use `lower_snake_case` and are append-only protocol identifiers.
enum EventType {
  testStarted('test_started'),
  testStep('test_step'),
  testEnded('test_ended'),
  localWrite('local_write'),
  dataUpdateSent('data_update_sent'),
  dataUpdateReceived('data_update_received'),
  dataUpdateApplied('data_update_applied'),
  conflictDetected('conflict_detected'),
  digestAnnounced('digest_announced'),
  digestCompared('digest_compared'),
  fullResendStarted('full_resend_started'),
  fullResendCompleted('full_resend_completed'),
  meshForward('mesh_forward'),
  queueOp('queue_op'),
  dedupDrop('dedup_drop'),
  peerConnect('peer_connect'),
  peerDisconnect('peer_disconnect'),
  faultInjected('fault_injected'),
  // Conflict-resilience telemetry.
  conflictRaised('conflict_raised'),
  conflictResolvedLocal('conflict_resolved_local'),
  conflictResolvedRemote('conflict_resolved_remote'),
  merkleWalkRound('merkle_walk_round'),
  merkleWalkRequestSent('merkle_walk_request_sent'),
  merkleWalkResponseReceived('merkle_walk_response_received'),
  rowRequestSent('row_request_sent'),
  rowRequestFulfilled('row_request_fulfilled'),
  // Orchestration UI — phase 1: discovery bridging.
  peerDiscovered('peer_discovered'),
  assertion('assertion');

  final String wire;
  const EventType(this.wire);

  /// Parse a wire-form string into an EventType. Throws if unknown.
  static EventType fromWire(String wire) {
    for (final t in EventType.values) {
      if (t.wire == wire) return t;
    }
    throw ArgumentError.value(wire, 'wire', 'unknown EventType');
  }
}
