import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('EventType', () {
    test('round-trips through .name and .fromWire()', () {
      for (final t in EventType.values) {
        expect(EventType.fromWire(t.wire), t);
      }
    });

    test('wire format is stable lowercase_underscores', () {
      expect(EventType.localWrite.wire, 'local_write');
      expect(EventType.dataUpdateSent.wire, 'data_update_sent');
      expect(EventType.digestAnnounced.wire, 'digest_announced');
      expect(EventType.meshForward.wire, 'mesh_forward');
      expect(EventType.assertion.wire, 'assertion');
    });

    test('fromWire throws on unknown', () {
      expect(() => EventType.fromWire('not_a_type'), throwsArgumentError);
    });

    test('conflict resilience event types — round-trip + wire stability', () {
      expect(EventType.fromWire('conflict_raised'), EventType.conflictRaised);
      expect(EventType.conflictRaised.wire, 'conflict_raised');
      expect(EventType.fromWire('conflict_resolved_local'),
          EventType.conflictResolvedLocal);
      expect(EventType.conflictResolvedLocal.wire, 'conflict_resolved_local');
      expect(EventType.fromWire('conflict_resolved_remote'),
          EventType.conflictResolvedRemote);
      expect(EventType.conflictResolvedRemote.wire, 'conflict_resolved_remote');
    });

    test('merkle walk telemetry event types — round-trip + wire stability', () {
      expect(EventType.fromWire('merkle_walk_round'),
          EventType.merkleWalkRound);
      expect(EventType.merkleWalkRound.wire, 'merkle_walk_round');
      expect(EventType.fromWire('merkle_walk_request_sent'),
          EventType.merkleWalkRequestSent);
      expect(EventType.merkleWalkRequestSent.wire, 'merkle_walk_request_sent');
      expect(EventType.fromWire('merkle_walk_response_received'),
          EventType.merkleWalkResponseReceived);
      expect(EventType.merkleWalkResponseReceived.wire,
          'merkle_walk_response_received');
    });

    test('row request telemetry event types — round-trip + wire stability', () {
      expect(EventType.fromWire('row_request_sent'), EventType.rowRequestSent);
      expect(EventType.rowRequestSent.wire, 'row_request_sent');
      expect(EventType.fromWire('row_request_fulfilled'),
          EventType.rowRequestFulfilled);
      expect(EventType.rowRequestFulfilled.wire, 'row_request_fulfilled');
    });

    test('peerDiscovered — round-trip + wire stability', () {
      expect(EventType.fromWire('peer_discovered'), EventType.peerDiscovered);
      expect(EventType.peerDiscovered.wire, 'peer_discovered');
    });
  });
}
