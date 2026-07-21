import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/message_handler.dart';

void main() {
  final handler = MessageHandler();

  group('MessageHandler', () {
    test('serializes and deserializes a sync_request message', () {
      final msg = BleMessage(
        messageId: 'msg-001',
        messageType: BleConstants.messageTypeSyncRequest,
        senderDeviceId: 'dev-a',
        senderLamportClock: 7,
        timestamp: DateTime(2024, 3, 1),
        ttl: 5,
        hopCount: 0,
        payload: {
          'lastSyncTime': null,
          'knownDevices': ['dev-b'],
          'dataTypes': ['patients'],
        },
      );

      final bytes = handler.encode(msg);
      final decoded = handler.decode(bytes);

      expect(decoded.messageId, msg.messageId);
      expect(decoded.messageType, BleConstants.messageTypeSyncRequest);
      expect(decoded.senderLamportClock, 7);
      expect(decoded.payload['knownDevices'], contains('dev-b'));
    });

    test('serializes and deserializes a data_update message', () {
      final msg = BleMessage(
        messageId: 'msg-002',
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: 'dev-a',
        senderLamportClock: 10,
        timestamp: DateTime(2024, 3, 1),
        ttl: 5,
        hopCount: 0,
        payload: {
          'dataType': 'patients',
          'operation': BleConstants.operationCreate,
          'records': [
            {'patientId': 'p1', 'firstName': 'Ada', 'lamportTimestamp': 10},
          ],
        },
      );

      final bytes = handler.encode(msg);
      final decoded = handler.decode(bytes);

      expect(decoded.payload['dataType'], 'patients');
      final records = decoded.payload['records'] as List;
      expect(records.first['firstName'], 'Ada');
    });

    test('serializes and deserializes an ack message', () {
      final msg = BleMessage(
        messageId: 'msg-003',
        messageType: BleConstants.messageTypeAck,
        senderDeviceId: 'dev-b',
        senderLamportClock: 11,
        timestamp: DateTime(2024, 3, 1),
        ttl: 5,
        hopCount: 0,
        payload: {
          'acknowledgedMessageId': 'msg-002',
          'status': 'success',
          'recordsProcessed': 1,
          'conflictsDetected': 0,
        },
      );

      final bytes = handler.encode(msg);
      final decoded = handler.decode(bytes);

      expect(decoded.payload['acknowledgedMessageId'], 'msg-002');
      expect(decoded.payload['status'], 'success');
    });

    test('decode throws SyncException on malformed bytes', () {
      expect(() => handler.decode([0, 1, 2, 3]), throwsA(isA<Exception>()));
    });

    test('data_update payload may carry senderStaffName for attribution', () {
      // Locks the contract used by ConflictNotifier — the originating
      // phone tags every data_update with the staff name so receivers can
      // attribute toasts ("Updated by Dr. Hussein") without a separate
      // known-devices lookup.
      final msg = BleMessage(
        messageId: 'msg-006',
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: 'dev-a',
        senderLamportClock: 12,
        timestamp: DateTime(2026, 4, 26),
        ttl: 5,
        hopCount: 0,
        payload: {
          'senderStaffName': 'Dr. Hussein',
          'dataType': BleConstants.dataTypeVitalSigns,
          'records': <Map<String, dynamic>>[],
        },
      );
      final round = handler.decode(handler.encode(msg));
      expect(round.payload['senderStaffName'], 'Dr. Hussein');
    });

    test('ack payload may carry highestLamportSeen for watermark advance', () {
      // Locks the contract used by SyncBloc — ESP32 firmware enriches each
      // ACK with the highest Lamport it has stored from this peer so the
      // sender can advance lastAckedLamport[peer] monotonically.
      final msg = BleMessage(
        messageId: 'msg-007',
        messageType: BleConstants.messageTypeAck,
        senderDeviceId: 'esp-1',
        senderLamportClock: 0,
        timestamp: DateTime(2026, 4, 26),
        ttl: 5,
        hopCount: 0,
        payload: {
          'ackedMessageId': 'msg-006',
          'highestLamportSeen': 42,
        },
      );
      final round = handler.decode(handler.encode(msg));
      expect(round.payload['highestLamportSeen'], 42);
    });
  });
}