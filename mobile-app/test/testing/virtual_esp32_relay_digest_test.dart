import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/testing/message_bus.dart';
import 'package:hms_offline/testing/virtual_esp32_relay.dart';

/// Verifies that the in-process relay correctly fans out digest
/// messages between phones — proves the ESP32-side dispatch works end
/// to end in simulation, complementing the (untestable-on-host)
/// firmware path.
void main() {
  late MessageBus bus;
  late VirtualEsp32Relay relay;
  final receivedByA = <BleMessage>[];
  final receivedByB = <BleMessage>[];
  final receivedByC = <BleMessage>[];

  setUp(() {
    bus = MessageBus();
    relay = VirtualEsp32Relay(deviceId: 'esp32-1', bus: bus);
    receivedByA.clear();
    receivedByB.clear();
    receivedByC.clear();
    bus.register('phone-A', (_, m) async => receivedByA.add(m));
    bus.register('phone-B', (_, m) async => receivedByB.add(m));
    bus.register('phone-C', (_, m) async => receivedByC.add(m));
  });

  tearDown(() {
    relay.dispose();
  });

  BleMessage syncRequest(String from) => BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeSyncRequest,
        senderDeviceId: from,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: const {},
      );

  BleMessage digestAnnounce(String from, String id, {int ttl = 5}) => BleMessage(
        messageId: id,
        messageType: BleConstants.messageTypeDigestAnnounce,
        senderDeviceId: from,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: ttl,
        hopCount: 0,
        payload: const {
          'patients': 'aaaaaa',
          'vital_signs': 'bbbbbb',
          'medical_records': 'cccccc',
        },
      );

  BleMessage digestRequest(String from, String id) => BleMessage(
        messageId: id,
        messageType: BleConstants.messageTypeDigestRequest,
        senderDeviceId: from,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: const {
          'tables': ['patients', 'vital_signs'],
        },
      );

  Future<void> register(String phoneId) =>
      bus.route(phoneId, 'esp32-1', syncRequest(phoneId));

  test('digest_announce fans out to all other registered phones', () async {
    await register('phone-A');
    await register('phone-B');
    await register('phone-C');
    receivedByA.clear();
    receivedByB.clear();
    receivedByC.clear();

    final m = digestAnnounce('phone-A', 'd-1');
    await bus.route('phone-A', 'esp32-1', m);

    // A should NOT receive its own announcement back; B and C should.
    expect(
      receivedByA.where((x) => x.messageType == BleConstants.messageTypeDigestAnnounce),
      isEmpty,
    );
    expect(
      receivedByB.singleWhere((x) =>
          x.messageType == BleConstants.messageTypeDigestAnnounce).messageId,
      'd-1',
    );
    expect(
      receivedByC.singleWhere((x) =>
          x.messageType == BleConstants.messageTypeDigestAnnounce).messageId,
      'd-1',
    );
  });

  test('digest_announce sender receives an ack', () async {
    await register('phone-A');
    receivedByA.clear();

    await bus.route('phone-A', 'esp32-1', digestAnnounce('phone-A', 'd-2'));

    final ack = receivedByA
        .singleWhere((x) => x.messageType == BleConstants.messageTypeAck);
    expect(ack.payload['acknowledgedMessageId'] ?? ack.payload['ackedMessageId'],
        'd-2');
  });

  test('duplicate digest_announce is dropped (dedup)', () async {
    await register('phone-A');
    await register('phone-B');
    receivedByB.clear();

    final m1 = digestAnnounce('phone-A', 'd-3');
    await bus.route('phone-A', 'esp32-1', m1);
    await bus.route('phone-A', 'esp32-1', m1);

    expect(
      receivedByB.where((x) => x.messageType == BleConstants.messageTypeDigestAnnounce
          && x.messageId == 'd-3'),
      hasLength(1),
    );
  });

  test('digest_request is fanned out the same way', () async {
    await register('phone-A');
    await register('phone-B');
    receivedByA.clear();
    receivedByB.clear();

    await bus.route('phone-B', 'esp32-1', digestRequest('phone-B', 'r-1'));

    expect(
      receivedByA.singleWhere((x) =>
          x.messageType == BleConstants.messageTypeDigestRequest).messageId,
      'r-1',
    );
    expect(
      receivedByB.where((x) => x.messageType == BleConstants.messageTypeDigestRequest),
      isEmpty,
    );
  });

  test('digest with TTL=0 is dropped', () async {
    await register('phone-A');
    await register('phone-B');
    receivedByB.clear();

    await bus.route(
      'phone-A',
      'esp32-1',
      digestAnnounce('phone-A', 'd-4', ttl: 0),
    );

    expect(receivedByB, isEmpty);
  });

  test('queued digest is delivered to a phone that connects later', () async {
    await register('phone-A');

    // B is not yet connected when A announces.
    await bus.route('phone-A', 'esp32-1', digestAnnounce('phone-A', 'd-5'));

    // B connects: should receive the queued digest_announce.
    await register('phone-B');

    expect(
      receivedByB.singleWhere((x) =>
          x.messageType == BleConstants.messageTypeDigestAnnounce).messageId,
      'd-5',
    );
  });

  test('digest_announce does NOT bump any sync_request ack lamport',
      () async {
    // The whole point of the asymmetry: digest messages relay through
    // the ESP32 but must not affect the watermark. Strictly: there is
    // no public way to introspect the relay's _highestLamportSeen
    // from this test, so we verify the proxy via behavior — issue a
    // sync_request before and after a digest, and ensure the
    // sync_request ack carries the same `highestLamportSeen` as
    // before the digest. (Phones never put data here when sending
    // digests, so the relay should leave it alone.)
    await register('phone-A');

    // Pull the ack for the original sync_request to learn its
    // highestLamportSeen baseline.
    final ackBefore = receivedByA
        .lastWhere((m) => m.messageType == BleConstants.messageTypeAck);
    final hlsBefore = ackBefore.payload['highestLamportSeen'];

    receivedByA.clear();
    await bus.route('phone-A', 'esp32-1', digestAnnounce('phone-A', 'd-6'));
    receivedByA.clear();

    // Reissue sync_request and inspect the ack.
    await register('phone-A');
    final ackAfter = receivedByA
        .lastWhere((m) => m.messageType == BleConstants.messageTypeAck);
    final hlsAfter = ackAfter.payload['highestLamportSeen'];

    expect(hlsAfter, hlsBefore);
  });

  // Bug-E regression (hardware retest 2026-05-19): the relay used to
  // re-flush the entire queue on every sync_request — including
  // messages a phone already received live moments earlier. This
  // wasted radio time, drove merkle-walk thrashing, and combined with
  // upstream bugs to stack spurious conflicts. The deep fix tracks
  // per-message delivery: once we've sent a queued entry to a phone
  // (live OR replay), don't send it again to that phone.
  group('per-peer delivery tracking', () {
    BleMessage dataUpdate(String from, String id) => BleMessage(
          messageId: id,
          messageType: BleConstants.messageTypeDataUpdate,
          senderDeviceId: from,
          senderLamportClock: 0,
          timestamp: DateTime.now(),
          ttl: 5,
          hopCount: 0,
          payload: const {
            'dataType': 'patients',
            'operation': 'update',
            'records': [],
          },
        );

    test(
      'live-forwarded message is NOT replayed on a later sync_request '
      'from the same phone',
      () async {
        // A and B both register.
        await bus.route('phone-A', 'esp32-1', syncRequest('phone-A'));
        await bus.route('phone-B', 'esp32-1', syncRequest('phone-B'));
        receivedByA.clear();
        receivedByB.clear();

        // B publishes a data_update. The relay fans it out live to A.
        await bus.route(
          'phone-B',
          'esp32-1',
          dataUpdate('phone-B', 'du-live-1'),
        );

        // A received it live exactly once.
        final liveOnA = receivedByA
            .where((m) => m.messageId == 'du-live-1')
            .toList();
        expect(liveOnA, hasLength(1),
            reason: 'live fan-out should deliver the message to A once');

        receivedByA.clear();

        // A reissues sync_request (e.g. AutoSyncScheduler periodic tick).
        // The relay's queue still contains du-live-1 — but A has it
        // already, so the queue flush must NOT re-deliver it to A.
        await bus.route('phone-A', 'esp32-1', syncRequest('phone-A'));

        final replayed = receivedByA
            .where((m) => m.messageId == 'du-live-1')
            .toList();
        expect(replayed, isEmpty,
            reason: 'Bug E: sync_request must not replay messages the '
                'requesting phone already received live');
      },
    );

    test(
      'queued message is replayed once to a phone that connects after '
      'enqueue, then never again on subsequent sync_requests',
      () async {
        // Only A is connected. B publishes a data_update — relay
        // enqueues it (no live destination).
        await bus.route('phone-A', 'esp32-1', syncRequest('phone-A'));
        receivedByA.clear();
        await bus.route(
          'phone-B',
          'esp32-1',
          dataUpdate('phone-B', 'du-queued-1'),
        );
        // A is connected, so it gets the live forward.
        expect(
          receivedByA.where((m) => m.messageId == 'du-queued-1'),
          hasLength(1),
        );
        receivedByA.clear();

        // C now connects via sync_request. The queued entry must
        // be flushed to C exactly once.
        await bus.route('phone-C', 'esp32-1', syncRequest('phone-C'));
        final firstFlushOnC = receivedByC
            .where((m) => m.messageId == 'du-queued-1')
            .toList();
        expect(firstFlushOnC, hasLength(1),
            reason: 'late-joining phone must receive the queued message');

        receivedByC.clear();

        // C reissues sync_request — must NOT receive du-queued-1 again.
        await bus.route('phone-C', 'esp32-1', syncRequest('phone-C'));
        final secondFlushOnC = receivedByC
            .where((m) => m.messageId == 'du-queued-1')
            .toList();
        expect(secondFlushOnC, isEmpty,
            reason: 'Bug E: a message must be delivered to a given phone '
                'at most once');
      },
    );
  });
}
