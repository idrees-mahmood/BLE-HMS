/// `ScenarioBuilder` — the `s` argument passed to `scenario(name, (s) {...})`.
///
/// Collects role declarations, timed steps, and assertions into the
/// [Scenario] data class assembled by the top-level `scenario(...)`
/// entry point. Most of the surface is intentionally tiny — it just
/// records what the DSL author declared.
library;

import '../assertion/assertion.dart';
import '../assertion/primitives.dart';
import '../role.dart';
import '../scenario_step.dart';
import 'action_recorder.dart';
import 'role_handle.dart';

/// Builder collected by the top-level `scenario(name, build)` helper.
///
/// All registration methods mutate the builder in place; once the
/// build callback returns, the builder is frozen into a [Scenario] (in
/// `scenario.dart`).
class ScenarioBuilder {
  ScenarioBuilder();

  final Map<int, Role> _roles = <int, Role>{};
  final ActionRecorder _recorder = ActionRecorder();
  final List<Assertion> _expectations = <Assertion>[];

  /// Read-only view of declared roles, keyed by id.
  Map<int, Role> get roles => Map<int, Role>.unmodifiable(_roles);

  /// Read-only view of recorded steps in declaration order.
  List<ScenarioStep> get steps => _recorder.steps;

  /// Read-only view of registered assertions.
  List<Assertion> get expectations =>
      List<Assertion>.unmodifiable(_expectations);

  /// Declare a role binding (when [site] / [kind] supplied), or look up
  /// an existing role and return a chaining [RoleHandle] (when only
  /// [id] is supplied).
  ///
  /// Declaration: `s.role(1, site: 'A', kind: RoleKind.sim)` — registers
  /// the role and returns a handle for chaining (rarely used at
  /// declaration time, but harmless).
  ///
  /// Lookup: `s.role(1)` — returns a deferred [RoleHandle] whose
  /// `createPatient(...)` / `editPatient(...)` methods produce
  /// [RoleAction]s for use inside `s.at(...).parallel([...])`.
  RoleHandle role(
    int id, {
    String? site,
    RoleKind? kind,
    String? deviceId,
    Duration joinAt = Duration.zero,
  }) {
    if (site != null || kind != null || deviceId != null) {
      if (site == null || kind == null) {
        throw ArgumentError(
          'role($id): site and kind are both required when declaring a role.',
        );
      }
      if (_roles.containsKey(id)) {
        throw StateError('role($id) already declared.');
      }
      if (joinAt < Duration.zero) {
        throw ArgumentError.value(
          joinAt, 'joinAt',
          'role($id): joinAt must be non-negative',
        );
      }
      _roles[id] = Role(
        id: id,
        site: site,
        kind: kind,
        deviceId: deviceId,
        joinAt: joinAt,
      );
      return RoleHandle.deferred(id);
    }
    if (!_roles.containsKey(id)) {
      throw StateError('role($id) referenced before declaration.');
    }
    return RoleHandle.deferred(id);
  }

  /// Begin a seed (T+0) step for the given [role]. Methods called on
  /// the returned [RoleHandle] register actions immediately at offset
  /// zero.
  RoleHandle seed({required int role}) {
    if (!_roles.containsKey(role)) {
      throw StateError('seed(role: $role): role not declared.');
    }
    return RoleHandle.seed(role, _recorder);
  }

  /// Begin a timed step at the given offset. Provide exactly one of
  /// [seconds] or [millis].
  AtBuilder at({int? seconds, int? millis}) {
    if ((seconds == null) == (millis == null)) {
      throw ArgumentError('at(): provide exactly one of seconds or millis.');
    }
    final at = seconds != null
        ? Duration(seconds: seconds)
        : Duration(milliseconds: millis!);
    return AtBuilder._(this, at);
  }

  /// Register an assertion to be evaluated post-test.
  void expect(Assertion assertion) {
    _expectations.add(assertion);
  }

  // ---------------------------------------------------------------------------
  // Phase 4 primitive ergonomics — convenience constructors so scenarios can
  // read like English: `s.expect(s.convergesWithin(...))`. Each method just
  // returns the matching primitive; wiring into `expect(...)` is the author's
  // call so they can compose, log, or wrap the assertion as they please.
  // ---------------------------------------------------------------------------

  /// Sugar for `ConvergesWithin(d)` — every reachable role's per-table
  /// digest must match within [d] of the last `local_write`.
  Assertion convergesWithin(Duration d) => ConvergesWithin(d);

  /// Sugar for `AllRolesAgree(table)`. [table] defaults to `'patients'`,
  /// matching the canonical engine table name (SyncEngine emits events
  /// with `payload.table` set via `DigestTable.patients = 'patients'`).
  /// An earlier default of singular `'patient'` silently never matched
  /// any event and caused the assertion to pass vacuously with 0 rows.
  Assertion allRolesAgree({String table = 'patients'}) => AllRolesAgree(table);

  /// Sugar for `RowConverges(rowId)`.
  Assertion rowConverges(String rowId) => RowConverges(rowId);

  /// Sugar for [NoDataLoss].
  Assertion noDataLoss() => NoDataLoss();

  /// Sugar for `EndToEndLatencyP99(under: under)`.
  Assertion endToEndLatencyP99({required Duration under}) =>
      EndToEndLatencyP99(under: under);

  /// Sugar for [NoLamportRegressions].
  Assertion noLamportRegressions() => NoLamportRegressions();

  /// Sugar for `MessageCountBelow(n)`.
  Assertion messageCountBelow(int n) => MessageCountBelow(n);

  /// Sugar for [TombstoneWins].
  Assertion tombstoneWins() => TombstoneWins();

  /// Sugar for `NoStuckFullResend(within: within)`. [within] defaults
  /// to the primitive's own 5-minute default.
  Assertion noStuckFullResend({Duration? within}) => within == null
      ? NoStuckFullResend()
      : NoStuckFullResend(within: within);

  /// Sugar for `RowCountParity(table, expected)` — per-device count of
  /// non-deleted rows in [table] must equal [expected] on every device.
  Assertion rowCountParity({required String table, required int expected}) =>
      RowCountParity(table: table, expected: expected);
}

/// Intermediate fluent object returned by `s.at(...)` so the author
/// can chain `.parallel([...])`.
class AtBuilder {
  AtBuilder._(this._builder, this._at);

  final ScenarioBuilder _builder;
  final Duration _at;

  /// Register a step at [_at] containing [actions] as its parallel set.
  ///
  /// Order within [actions] is preserved (mirrors `ScenarioStep`'s
  /// declaration-order contract).
  ScenarioStep parallel(List<RoleAction> actions) {
    final humanAt = _at.inMilliseconds % 1000 == 0
        ? '${_at.inSeconds}s'
        : '${_at.inMilliseconds}ms';
    return _builder._recorder.add(ScenarioStep(
      at: _at,
      name: 'T+$humanAt parallel(${actions.length})',
      actions: List<RoleAction>.unmodifiable(actions),
    ));
  }
}
