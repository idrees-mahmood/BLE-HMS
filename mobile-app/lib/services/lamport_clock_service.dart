import 'dart:math';

import 'package:hms_offline/data/database/daos/device_metadata_dao.dart';

class LamportClockService {
  final DeviceMetadataDao _dao;
  final String _deviceId;

  /// Optional self-healing seed source: the highest `lamportTimestamp`
  /// across the local data tables. Injected so the service stays decoupled
  /// from the row tables. When supplied, [init] seeds from the MAX of the
  /// stored clock and this — so a crash that committed rows but lost the
  /// clock persist cannot let the next local write reuse a Lamport that is
  /// already durable on a row.
  final Future<int> Function()? _highestRowLamport;

  int _clock = 0;

  LamportClockService(
    this._dao,
    this._deviceId, {
    Future<int> Function()? highestRowLamport,
  }) : _highestRowLamport = highestRowLamport;

  int get current => _clock;

  Future<void> init() async {
    final meta = await _dao.getDevice();
    var seed = meta?.lamportClock ?? 0;
    if (_highestRowLamport != null) {
      final rowMax = await _highestRowLamport!();
      if (rowMax > seed) seed = rowMax;
    }
    _clock = seed;
  }

  int tick() {
    _clock++;
    return _clock;
  }

  void update(int received) {
    _clock = max(_clock, received) + 1;
  }

  Future<void> persist() => _dao.updateLamportClock(_deviceId, _clock);
}
