// test/mesh/core/convergence_report.dart

class DeviceSnapshot {
  final String deviceId;
  final String deviceName;
  final int patientCount;
  final int vitalCount;
  final int recordCount;
  final Set<String> patientIds;
  final Set<String> vitalIds;
  final Set<String> recordIds;

  const DeviceSnapshot({
    required this.deviceId,
    required this.deviceName,
    required this.patientCount,
    required this.vitalCount,
    required this.recordCount,
    required this.patientIds,
    required this.vitalIds,
    required this.recordIds,
  });
}

class ConflictDetail {
  final String recordId;
  final String recordType;
  final String winnerDeviceId;
  final String loserDeviceId;
  final String rule;

  const ConflictDetail({
    required this.recordId,
    required this.recordType,
    required this.winnerDeviceId,
    required this.loserDeviceId,
    required this.rule,
  });
}

class ConvergenceReport {
  final bool passed;
  final Duration totalDuration;
  final int totalMessagesExchanged;
  final List<DeviceSnapshot> snapshots;
  final List<ConflictDetail> conflicts;
  final List<String> mismatches;

  const ConvergenceReport({
    required this.passed,
    required this.totalDuration,
    required this.totalMessagesExchanged,
    required this.snapshots,
    this.conflicts = const [],
    this.mismatches = const [],
  });
}

class IntegrityReport {
  final bool passed;
  final int totalUniqueRecords;
  final List<String> missingRecords;
  final List<String> phantomRecords;
  final List<String> duplicateRecords;

  const IntegrityReport({
    required this.passed,
    required this.totalUniqueRecords,
    this.missingRecords = const [],
    this.phantomRecords = const [],
    this.duplicateRecords = const [],
  });
}
