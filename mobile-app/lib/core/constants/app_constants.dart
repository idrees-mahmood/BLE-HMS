class AppConstants {
  AppConstants._();

  static const String appName = 'HMS - Offline';
  static const String dbFileName = 'hms.db';
  static const int dbSchemaVersion = 1;

  // Sync settings
  static const int backgroundSyncIntervalMinutes = 15;
  static const int backgroundSyncMaxRuntimeSeconds = 30;
  static const int syncBatchSize = 10;
  // Payload size per BLE notification. Must be strictly less than the
  // negotiated ATT MTU (typically 512) minus the 3-byte ATT header to
  // avoid silent truncation. 500 is a safe compromise that preserves
  // throughput while leaving headroom for MTU negotiation variations.
  static const int bleMessageMtu = 500;
  static const int messageTtlDefault = 5;
  static const int messageQueueMaxRetries = 3;

  /// How often the periodic auto-sync tick should fire a
  /// `digest_announce` (in tick units). With the default 120 s base
  /// period this puts a digest exchange on the wire roughly every
  /// 10 minutes — frequent enough to catch steady-state drift,
  /// infrequent enough that the bandwidth cost of a hash is
  /// negligible. Reconnect-edge announces (in main.dart's
  /// TetherSession listener) are independent of this cadence.
  /// See docs/sync-design-evolution.md §3.4.
  static const int digestPeriodicEvery = 5;

  /// How often [`ConflictReconciler.reconcileAll`] fires from the
  /// periodic auto-sync tick (in tick units). Every 10 ticks
  /// (≈ 20 minutes at the default 120 s base period) is rare enough
  /// that the table scan is negligible, but frequent enough that a
  /// hypothetical write-path bug that miscaches `conflict_pending`
  /// can't sit stale for hours. The reconciler is a defence-in-depth
  /// safety net; the transactional update in `ConflictQueueService`
  /// is the primary correctness mechanism.
  static const int reconcileEveryNRounds = 10;

  // Staff roles
  static const List<String> staffRoles = [
    'Doctor',
    'Nurse',
    'Paramedic',
    'Other',
  ];

  // Medical record types
  static const String recordTypeVitalSigns = 'vital_signs';
  static const String recordTypeDiagnosis = 'diagnosis';
  static const String recordTypeTreatment = 'treatment';
  static const String recordTypeNote = 'note';

  // Medical record statuses
  static const String recordStatusActive = 'active';
  static const String recordStatusResolved = 'resolved';
  static const String recordStatusOngoing = 'ongoing';

  // Severity levels
  static const String severityCritical = 'critical';
  static const String severityHigh = 'high';
  static const String severityNormal = 'normal';
  static const String severityLow = 'low';

  // Vital sign normal ranges (for warning indicators)
  static const double tempMinC = 35.0;
  static const double tempMaxC = 42.0;
  static const int heartRateMin = 40;
  static const int heartRateMax = 180;
  static const int systolicBpMin = 70;
  static const int systolicBpMax = 200;
  static const int diastolicBpMin = 40;
  static const int diastolicBpMax = 130;
  static const int respiratoryRateMin = 8;
  static const int respiratoryRateMax = 40;
  static const int oxygenSaturationMin = 85;
  static const int oxygenSaturationMax = 100;
}
