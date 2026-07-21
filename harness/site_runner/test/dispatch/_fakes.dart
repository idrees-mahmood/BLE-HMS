import 'package:harness_site_runner/src/dispatch/runtime_facade.dart';

class CreatePatientCall {
  CreatePatientCall({
    this.patientId,
    required this.firstName,
    this.lastName,
    this.gender,
    this.ward,
  });
  final String? patientId;
  final String firstName;
  final String? lastName;
  final String? gender;
  final String? ward;
}

class EditPatientCall {
  EditPatientCall({
    required this.patientId,
    this.firstName,
    this.lastName,
  });
  final String patientId;
  final String? firstName;
  final String? lastName;
}

class CreateVitalCall {
  CreateVitalCall({
    required this.patientId,
    this.vitalId,
    this.temperature,
    this.heartRate,
    this.systolicBp,
    this.diastolicBp,
  });
  final String patientId;
  final String? vitalId;
  final double? temperature;
  final int? heartRate;
  final int? systolicBp;
  final int? diastolicBp;
}

class CreateRecordCall {
  CreateRecordCall({
    required this.patientId,
    required this.recordType,
    this.recordId,
    this.recordData,
    this.severity,
    this.status,
  });
  final String patientId;
  final String recordType;
  final String? recordId;
  final String? recordData;
  final String? severity;
  final String? status;
}

class EditRecordCall {
  EditRecordCall({
    required this.recordId,
    this.recordType,
    this.recordData,
    this.severity,
    this.status,
  });
  final String recordId;
  final String? recordType;
  final String? recordData;
  final String? severity;
  final String? status;
}

class ResolveCall {
  ResolveCall({
    required this.tableName,
    required this.rowId,
    required this.winningBranchId,
  });
  final String tableName;
  final String rowId;
  final String winningBranchId;
}

class FakeRuntimeFacade implements RuntimeFacade {
  FakeRuntimeFacade({this.throwOnCreate = false});
  final bool throwOnCreate;

  @override
  String get deviceId => 'sim-A1';
  @override
  int get roleId => 1;

  final createPatientCalls = <CreatePatientCall>[];
  final editPatientCalls = <EditPatientCall>[];
  final deletePatientCalls = <String>[];
  final createVitalCalls = <CreateVitalCall>[];
  final createRecordCalls = <CreateRecordCall>[];
  final editRecordCalls = <EditRecordCall>[];
  final resolveCalls = <ResolveCall>[];
  int forceFlushCalls = 0;
  Duration? lastForceFlushMaxWait;
  int forceDigestCalls = 0;
  Duration? lastForceDigestMaxWait;
  int waitConvergenceCalls = 0;
  Duration? lastWaitConvergenceTimeout;

  // Query call counters.
  int listPatientsCalls = 0;
  String? lastGetPatientId;
  int listBranchesCalls = 0;
  String? lastListBranchesTable;
  String? lastListBranchesRow;
  int getDigestCalls = 0;
  int? lastGetEventLogSince;

  // Stubbed query results — tests can override.
  List<Map<String, Object?>> patientsRows = const [
    {'id': 'P1', 'first_name': 'Alpha'},
  ];
  Map<String, Object?>? patientRow = const {
    'id': 'P1',
    'first_name': 'Alpha',
  };
  List<Map<String, Object?>> branchRows = const [];
  Map<String, Object?> digestRow = const {'lamport': 0};
  List<Map<String, Object?>> eventLogRows = const [];

  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) async {
    if (throwOnCreate) throw StateError('boom');
    createPatientCalls.add(
      CreatePatientCall(
        patientId: patientId,
        firstName: firstName ?? '',
        lastName: lastName,
        gender: gender,
        ward: ward,
      ),
    );
  }

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) async {
    editPatientCalls.add(
      EditPatientCall(
        patientId: patientId,
        firstName: firstName,
        lastName: lastName,
      ),
    );
  }

  @override
  Future<void> deletePatient(String patientId) async {
    deletePatientCalls.add(patientId);
  }

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) async {
    createRecordCalls.add(
      CreateRecordCall(
        patientId: patientId,
        recordType: recordType,
        recordId: recordId,
        recordData: recordData,
        severity: severity,
        status: status,
      ),
    );
  }

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) async {
    editRecordCalls.add(
      EditRecordCall(
        recordId: recordId,
        recordType: recordType,
        recordData: recordData,
        severity: severity,
        status: status,
      ),
    );
  }

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async {
    createVitalCalls.add(
      CreateVitalCall(
        patientId: patientId,
        vitalId: vitalId,
        temperature: temperature,
        heartRate: heartRate,
        systolicBp: systolicBp,
        diastolicBp: diastolicBp,
      ),
    );
  }

  @override
  Future<void> resolveConflict({
    required String tableName,
    required String rowId,
    required String winningBranchId,
  }) async {
    resolveCalls.add(
      ResolveCall(
        tableName: tableName,
        rowId: rowId,
        winningBranchId: winningBranchId,
      ),
    );
  }

  @override
  Future<void> forceFlush({Duration? maxWait}) async {
    forceFlushCalls++;
    lastForceFlushMaxWait = maxWait;
  }

  @override
  Future<void> forceDigest({Duration? maxWait}) async {
    forceDigestCalls++;
    lastForceDigestMaxWait = maxWait;
  }

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async {
    waitConvergenceCalls++;
    lastWaitConvergenceTimeout = timeout;
  }

  @override
  Future<List<Map<String, Object?>>> listPatients() async {
    listPatientsCalls++;
    return patientsRows;
  }

  @override
  Future<Map<String, Object?>?> getPatient(String patientId) async {
    lastGetPatientId = patientId;
    return patientRow;
  }

  @override
  Future<List<Map<String, Object?>>> listBranches({
    String? tableName,
    String? rowId,
  }) async {
    listBranchesCalls++;
    lastListBranchesTable = tableName;
    lastListBranchesRow = rowId;
    return branchRows;
  }

  @override
  Future<Map<String, Object?>> getDigest() async {
    getDigestCalls++;
    return digestRow;
  }

  @override
  Future<List<Map<String, Object?>>> getEventLog({int? sinceLamport}) async {
    lastGetEventLogSince = sinceLamport;
    return eventLogRows;
  }
}
