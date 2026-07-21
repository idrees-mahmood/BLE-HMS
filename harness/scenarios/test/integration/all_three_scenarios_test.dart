/// scenario integration coverage — final integration smoke test.
///
/// Runs all three Phase 7 example scenarios through the in-sim
/// `ScenarioRunner` with mock `RoleRuntime`s that emit synthetic
/// events into an in-memory SQLite using the shared schema helper.
/// Verifies that:
///
///   * each scenario builds and runs through `ScenarioRunner` without
///     exception;
///   * each scenario produces the expected event-type categories
///     (the ones authors said they would produce — `local_write`,
///     `data_update_applied`, `digest_announced`, `mesh_forward`);
///   * each scenario registers its expected assertion roster (we
///     check the assertion *names*, not their pass/fail outcomes —
///     evaluation needs a fully populated SQLite that only the
///     real-hardware runs produce).
///
/// The three less-common event types
/// (`full_resend_started/completed`, `dedup_drop`, `queue_op`
/// overflow) are NOT asserted here by this simulator integration test:
/// they are exercised by the corresponding extended-primitive tests
/// in focused primitive tests and hardware verification runs.
///
/// The test is intentionally a single large case (~150 LOC) — it is
/// the "everything wired" smoke test for the harness as a whole and
/// reads top-to-bottom.
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../../example/01-baseline-convergence.dart';
import '../../example/02-partition-heal.dart';
import '../../example/03-three-site-chain.dart';
import '../assertion/_schema_helper.dart';

/// Mock RoleRuntime that forwards every action into the test's event
/// bus, where it materialises as a synthetic event row. Exercises the
/// minimum event-type set the assertion primitives consume.
class _EmittingRuntime implements RoleRuntime {
  _EmittingRuntime(this.roleId, this._db, this._testId, this._site);

  @override
  final int roleId;
  final Database _db;
  final String _testId;
  final String _site;
  String get _deviceId => 'sim-$_site$roleId';
  int _wall = 0;

  void _seed(String type, Map<String, Object?> payload) {
    _wall += 1;
    seedEvent(
      _db,
      testId: _testId,
      eventType: type,
      deviceId: _deviceId,
      site: _site,
      role: roleId,
      wallTimeMs: _wall,
      payload: payload,
    );
  }

  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) async {
    final id = patientId ?? 'P-mint-$roleId-$_wall';
    _seed('local_write', {'table': 'patient', 'row_id': id});
    _seed('data_update_sent', {
      'table': 'patient',
      'row_id': id,
      'peer_device_id': 'peer',
      'byte_size': 64,
    });
    _seed('mesh_forward', {'message_id': 'mid-$_wall', 'fan_out': 1});
  }

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) async {
    _seed('local_write', {'table': 'patient', 'row_id': patientId});
    _seed('mesh_forward', {'message_id': 'mid-$_wall', 'fan_out': 1});
  }

  @override
  Future<void> deletePatient(String patientId) async =>
      _seed('local_write', {'table': 'patient', 'row_id': patientId});

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async =>
      _seed('local_write', {'table': 'vital_signs'});

  @override
  Future<void> editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async =>
      _seed('local_write', {'table': 'vital_signs', 'row_id': vitalId});

  @override
  Future<void> deleteVital(String vitalId) async =>
      _seed('local_write', {'table': 'vital_signs', 'row_id': vitalId});

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) async =>
      _seed('local_write', {'table': 'medical_records'});

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) async =>
      _seed(
          'local_write', {'table': 'medical_records', 'row_id': recordId});

  @override
  Future<void> deleteRecord(String recordId) async =>
      _seed('local_write', {'table': 'medical_records', 'row_id': recordId});

  @override
  Future<void> forceFlush({Duration? maxWait}) async =>
      _seed('data_update_applied', {
        'table': 'patient',
        'row_id': 'P1',
        'send_seq': _wall,
        'sender_device_id': 'peer',
      });

  @override
  Future<void> forceDigest({Duration? maxWait}) async {
    _seed('digest_announced', {'table': 'patient'});
    _seed('digest_compared', {
      'table': 'patient',
      'peer_a_device': _deviceId,
      'peer_b_device': 'peer',
      'hash_match': true,
    });
  }

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async =>
      _seed('data_update_applied', {
        'table': 'patient',
        'row_id': 'P1',
        'send_seq': _wall,
        'sender_device_id': 'peer',
      });

  @override
  Future<void> injectDrop(
    double rate, {
    Duration? duration,
    String? scope,
  }) async {
    /* fault control — no event emission */
  }

  @override
  Future<void> injectLatency(
    (int, int) rangeMs, {
    Duration? duration,
    String? scope,
  }) async {
    /* fault control — no event emission */
  }

  @override
  Future<void> partition(List<int> groupA, List<int> groupB) async {
    /* topology change — no event emission */
  }

  @override
  Future<void> healPartition() async {
    /* topology change — no event emission */
  }

  @override
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async =>
      throw UnimplementedError();

  @override
  Future<void> advanceTime(Duration d) async {
    /* clock control — no event emission */
  }
}

void main() {
  test(
      'all three Phase 7 example scenarios run end-to-end and produce'
      ' the expected event categories + assertion rosters', () {
    final runs = <({String name, Scenario scenario, String testId})>[
      (
        name: 'baseline-convergence',
        scenario: baselineConvergence(),
        testId: 'baseline-convergence-test'
      ),
      (
        name: 'partition-heal',
        scenario: partitionHeal(),
        testId: 'partition-heal-test'
      ),
      (
        name: 'three-site-chain',
        scenario: threeSiteChain(),
        testId: 'three-site-chain-test'
      ),
    ];

    for (final r in runs) {
      // 1) The scenario builds with the documented name.
      expect(r.scenario.name, r.name, reason: 'scenario name (${r.name})');

      // 2) Every scenario registers a non-empty assertion roster.
      //    This is the pre-evaluation scenario-contract check:
      //    we verify the *list* of registered assertions, not
      //    their outcomes.
      final names = r.scenario.expectations.map((a) => a.name).toList();
      expect(names, isNotEmpty, reason: '${r.name} has no expectations');
      expect(names, contains('converges_within'),
          reason: '${r.name} missing converges_within');
      expect(names, contains('all_roles_agree(patient)'),
          reason: '${r.name} missing all_roles_agree(patient)');
      expect(names, contains('no_lamport_regressions'),
          reason: '${r.name} missing no_lamport_regressions');

      // 3) Run through ScenarioRunner with synthetic emitters, into
      //    an in-memory SQLite using the Phase 4 schema helper.
      final db = sqlite3.openInMemory();
      addTearDown(db.dispose);
      createEventsSchema(db);

      fakeAsync((fa) {
        ScenarioRunner(
          scenario: r.scenario,
          anchorWallTimeMs: 0,
          roleRuntime: (id) {
            final role = r.scenario.roles[id];
            final site = role?.site ?? 'A';
            return _EmittingRuntime(id, db, r.testId, site);
          },
          now: () => fa.elapsed.inMilliseconds,
        ).start();
        // Generously elapse past the longest wait — partition-heal's
        // T+95s waitForConvergence is the upper bound.
        fa.elapse(const Duration(seconds: 120));
      });

      // 4) Verify the synthetic event collections are non-empty for
      //    the categories every scenario is designed to produce.
      final localWrites = db.select(
        'SELECT COUNT(*) AS n FROM events '
        "WHERE test_id = ? AND event_type = 'local_write'",
        <Object?>[r.testId],
      ).first['n'] as int;
      expect(localWrites, greaterThan(0),
          reason: '${r.name} produced no local_write events');

      final meshForwards = db.select(
        'SELECT COUNT(*) AS n FROM events '
        "WHERE test_id = ? AND event_type = 'mesh_forward'",
        <Object?>[r.testId],
      ).first['n'] as int;
      expect(meshForwards, greaterThan(0),
          reason: '${r.name} produced no mesh_forward events');

      // 5) Either forceDigest or waitForConvergence must have fired,
      //    seeding at least one of the digest / data_update_applied
      //    event categories. Both example scenarios 02 and 03 force
      //    a digest; scenario 01 has no explicit forceFlush /
      //    waitForConvergence, so we tolerate either being non-zero.
      final digestPlusApplied = db.select(
        'SELECT COUNT(*) AS n FROM events '
        "WHERE test_id = ? AND event_type IN "
        "('digest_announced', 'digest_compared', 'data_update_applied')",
        <Object?>[r.testId],
      ).first['n'] as int;
      if (r.name != 'baseline-convergence') {
        expect(digestPlusApplied, greaterThan(0),
            reason: '${r.name} produced no digest/applied events');
      }
    }
  });
}
