library;

import 'dart:async';

import 'package:hms_offline/features/sync/tether/tether_status.dart';

import '../dispatch/runtime_facade.dart';
import '../ipc/ipc_messages.dart';
import '../sim_phone_node.dart';
import 'role_peer.dart';
import 'sim_role_runtime.dart';

class LocalRolePeer implements RolePeer {
  @override
  final String deviceId;
  @override
  final int roleId;
  final SimPhoneNode node;
  final String site;

  final SimRoleRuntime _runtime;
  late final StreamSubscription<TetherStatus> _tetherSub;
  late final StreamSubscription<dynamic> _lwSub;
  late final StreamSubscription<dynamic> _duSub;
  final StreamController<TetherStatusEvent> _tetherCtrl =
      StreamController<TetherStatusEvent>.broadcast();
  final StreamController<Map<String, Object?>> _eventCtrl =
      StreamController<Map<String, Object?>>.broadcast();

  LocalRolePeer({
    required this.deviceId,
    required this.roleId,
    required this.node,
    required this.site,
  }) : _runtime = SimRoleRuntime.forNode(
            roleId: roleId, deviceId: deviceId, node: node) {
    _tetherSub = node.statusStream.listen((s) {
      _tetherCtrl.add(_statusToEvent(s));
    });
    _lwSub = node.virtualPhone.syncEngine.localWrites.listen((w) {
      _eventCtrl.add({
        'event_type': 'local_write',
        'device_id': deviceId,
        'role_id': roleId,
        'site': site,
        'table': w.table,
        'row_id': w.rowId,
        'lamport': w.lamport,
        'wall_time_ms': w.wallTimeMs,
      });
    });
    _duSub = node.virtualPhone.syncEngine.dataUpdatesApplied.listen((u) {
      _eventCtrl.add({
        'event_type': 'data_update_applied',
        'device_id': deviceId,
        'role_id': roleId,
        'site': site,
        'table': u.table,
        'row_id': u.rowId,
        'lamport': u.lamport,
        'wall_time_ms': u.wallTimeMs,
        'from_device_id': u.fromDeviceId,
      });
    });
  }

  @override
  RuntimeFacade get runtime => _runtime;
  @override
  Stream<TetherStatusEvent> get tetherEvents => _tetherCtrl.stream;
  @override
  Stream<Map<String, Object?>> get eventStream => _eventCtrl.stream;

  @override
  Future<void> beginTether() => node.beginTether();

  @override
  Future<void> stop() async {
    await _tetherSub.cancel();
    await _lwSub.cancel();
    await _duSub.cancel();
    if (!_tetherCtrl.isClosed) await _tetherCtrl.close();
    if (!_eventCtrl.isClosed) await _eventCtrl.close();
    await node.stop();
  }

  TetherStatusEvent _statusToEvent(TetherStatus s) => switch (s) {
        Tethered(:final deviceId, :final rssi) =>
          TetherStatusEvent(status: 'tethered', peerId: deviceId, rssi: rssi),
        Searching() => const TetherStatusEvent(status: 'searching'),
        Reconnecting() => const TetherStatusEvent(status: 'reconnecting'),
        Disconnected() => const TetherStatusEvent(status: 'disconnected'),
        AdapterOff() => const TetherStatusEvent(status: 'adapter_off'),
        PermissionMissing() =>
          const TetherStatusEvent(status: 'permission_missing'),
        Unsupported() => const TetherStatusEvent(status: 'unsupported'),
        Idle() => const TetherStatusEvent(status: 'idle'),
      };
}
