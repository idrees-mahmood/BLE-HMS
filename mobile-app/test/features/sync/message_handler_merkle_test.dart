import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/merkle/merkle_message.dart';
import 'package:hms_offline/features/sync/message_handler.dart';

/// Merkle message support: round-trip codecs for the three Merkle anti-entropy
/// wire envelopes. These tests pin the JSON shape so any change to
/// the field names / variant detection requires a coordinated change
/// here and on each responder (mobile + ESP32).
void main() {
  group('MerkleWalkRequest', () {
    test('round-trip JSON', () {
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const [0, 1, 0],
        expectedNodeHash: 'a' * 32,
      );
      final back = MerkleWalkRequest.fromJson(req.toJson());
      expect(back.table, 'patients');
      expect(back.path, [0, 1, 0]);
      expect(back.expectedNodeHash, 'a' * 32);
    });

    test('empty path is legal (root probe)', () {
      final req = MerkleWalkRequest(
        table: 'vital_signs',
        path: const [],
        expectedNodeHash: 'b' * 32,
      );
      final back = MerkleWalkRequest.fromJson(req.toJson());
      expect(back.path, isEmpty);
    });

    test('empty expected_node_hash is legal (initiator has empty tree)', () {
      final req = MerkleWalkRequest(
        table: 'medical_records',
        path: const [0],
        expectedNodeHash: '',
      );
      final back = MerkleWalkRequest.fromJson(req.toJson());
      expect(back.expectedNodeHash, '');
    });
  });

  group('MerkleWalkResponse', () {
    test('internal-node variant round-trips', () {
      final r = MerkleWalkResponse.internal(
        table: 'patients',
        path: const [0],
        leftHash: 'a' * 32,
        rightHash: 'b' * 32,
      );
      final back = MerkleWalkResponse.fromJson(r.toJson());
      expect(back.isInternal, isTrue);
      expect(back.isLeaf, isFalse);
      expect(back.isEmpty, isFalse);
      expect(back.leftHash, 'a' * 32);
      expect(back.rightHash, 'b' * 32);
      expect(back.path, [0]);
    });

    test('leaf variant round-trips', () {
      final r = MerkleWalkResponse.leaf(
        table: 'patients',
        path: const [0, 1, 0],
        rowId: 'P5',
        leafHash: 'c' * 32,
      );
      final back = MerkleWalkResponse.fromJson(r.toJson());
      expect(back.isLeaf, isTrue);
      expect(back.isInternal, isFalse);
      expect(back.isEmpty, isFalse);
      expect(back.rowId, 'P5');
      expect(back.leafHash, 'c' * 32);
    });

    test('empty-subtree variant round-trips', () {
      final r = MerkleWalkResponse.empty(
        table: 'patients',
        path: const [1, 1],
      );
      final back = MerkleWalkResponse.fromJson(r.toJson());
      expect(back.isEmpty, isTrue);
      expect(back.isInternal, isFalse);
      expect(back.isLeaf, isFalse);
      expect(back.rowId, isNull);
      expect(back.leftHash, isNull);
    });

    test('internal JSON has both left_hash and right_hash, no leaf key', () {
      final r = MerkleWalkResponse.internal(
        table: 't',
        path: const [0],
        leftHash: 'a' * 32,
        rightHash: 'b' * 32,
      );
      final j = r.toJson();
      expect(j.containsKey('left_hash'), isTrue);
      expect(j.containsKey('right_hash'), isTrue);
      expect(j.containsKey('leaf'), isFalse);
    });

    test('leaf JSON has nested leaf object, no left/right', () {
      final r = MerkleWalkResponse.leaf(
        table: 't',
        path: const [0],
        rowId: 'X',
        leafHash: 'a' * 32,
      );
      final j = r.toJson();
      expect(j['leaf'], isA<Map>());
      expect((j['leaf'] as Map)['row_id'], 'X');
      expect(j.containsKey('left_hash'), isFalse);
    });

    test('empty JSON has leaf=null', () {
      final r = MerkleWalkResponse.empty(table: 't', path: const [0]);
      final j = r.toJson();
      expect(j.containsKey('leaf'), isTrue);
      expect(j['leaf'], isNull);
    });
  });

  group('RowRequest', () {
    test('round-trip JSON', () {
      final r = RowRequest(table: 'patients', rowId: 'P5');
      final back = RowRequest.fromJson(r.toJson());
      expect(back.table, 'patients');
      expect(back.rowId, 'P5');
    });
  });

  group('BleMessage envelope integration', () {
    /// The Merkle messages travel inside the `payload` slot of a
    /// [BleMessage]. Verify the full encode→bytes→decode path keeps
    /// the JSON shape intact through the codec.
    const handler = MessageHandler();

    test('merkle_walk_request round-trips through BleMessage', () {
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const [0, 1],
        expectedNodeHash: 'a' * 32,
      );
      final envelope = BleMessage(
        messageId: 'm-1',
        messageType: BleConstants.messageTypeMerkleWalkRequest,
        senderDeviceId: 'phone-A',
        senderLamportClock: 7,
        timestamp: DateTime.utc(2026, 5, 14),
        ttl: 5,
        hopCount: 0,
        payload: req.toJson(),
      );
      final bytes = handler.encode(envelope);
      final back = handler.decode(bytes);
      expect(back.messageType, BleConstants.messageTypeMerkleWalkRequest);
      final decoded = MerkleWalkRequest.fromJson(back.payload);
      expect(decoded.table, 'patients');
      expect(decoded.path, [0, 1]);
      expect(decoded.expectedNodeHash, 'a' * 32);
    });

    test('merkle_walk_response (leaf) round-trips through BleMessage', () {
      final resp = MerkleWalkResponse.leaf(
        table: 'medical_records',
        path: const [0, 1, 0],
        rowId: 'R42',
        leafHash: 'd' * 32,
      );
      final envelope = BleMessage(
        messageId: 'm-2',
        messageType: BleConstants.messageTypeMerkleWalkResponse,
        senderDeviceId: 'phone-B',
        senderLamportClock: 8,
        timestamp: DateTime.utc(2026, 5, 14),
        ttl: 5,
        hopCount: 0,
        payload: resp.toJson(),
      );
      final back = handler.decode(handler.encode(envelope));
      expect(back.messageType, BleConstants.messageTypeMerkleWalkResponse);
      final decoded = MerkleWalkResponse.fromJson(back.payload);
      expect(decoded.isLeaf, isTrue);
      expect(decoded.rowId, 'R42');
    });

    test('row_request round-trips through BleMessage', () {
      final r = RowRequest(table: 'vital_signs', rowId: 'V9');
      final envelope = BleMessage(
        messageId: 'm-3',
        messageType: BleConstants.messageTypeRowRequest,
        senderDeviceId: 'phone-A',
        senderLamportClock: 9,
        timestamp: DateTime.utc(2026, 5, 14),
        ttl: 5,
        hopCount: 0,
        payload: r.toJson(),
      );
      final back = handler.decode(handler.encode(envelope));
      expect(back.messageType, BleConstants.messageTypeRowRequest);
      final decoded = RowRequest.fromJson(back.payload);
      expect(decoded.table, 'vital_signs');
      expect(decoded.rowId, 'V9');
    });
  });

  group('BleConstants Merkle message type identifiers', () {
    test('all three constants match the wire protocol strings', () {
      expect(BleConstants.messageTypeMerkleWalkRequest, 'merkle_walk_request');
      expect(
          BleConstants.messageTypeMerkleWalkResponse, 'merkle_walk_response');
      expect(BleConstants.messageTypeRowRequest, 'row_request');
    });
  });
}
