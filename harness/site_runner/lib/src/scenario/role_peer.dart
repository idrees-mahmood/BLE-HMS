library;

import 'dart:async';

import '../dispatch/runtime_facade.dart';
import '../ipc/ipc_messages.dart';

/// A role's runtime container. Two implementations:
///   - LocalRolePeer: in-process SimPhoneNode (single-phone-per-Mac)
///   - WorkerRolePeer: child subprocess (multi-phone-per-Mac)
///
/// Same interface so RoleLifecycle / SiteRunner can ignore which.
abstract interface class RolePeer {
  String get deviceId;
  int get roleId;
  RuntimeFacade get runtime;
  Stream<TetherStatusEvent> get tetherEvents;
  Stream<Map<String, Object?>> get eventStream;
  Future<void> beginTether();
  Future<void> stop();
}
