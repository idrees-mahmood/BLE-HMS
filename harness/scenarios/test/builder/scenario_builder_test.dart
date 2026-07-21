import 'package:harness_scenarios/src/actions/crud_actions.dart';
import 'package:harness_scenarios/src/assertion/assertion.dart';
import 'package:harness_scenarios/src/role.dart';
import 'package:harness_scenarios/src/scenario.dart';
import 'package:harness_scenarios/src/scenario_step.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Stand-in [Assertion] used purely so `s.expect(...)` has something
/// concrete while testing builder registration.
class _StubAssertion extends Assertion {
  _StubAssertion(this._name);
  final String _name;
  @override
  String get name => _name;
  @override
  AssertionResult evaluate(Database db, String testId) =>
      const AssertionResult.pass();
  @override
  Map<String, Object?> describe() =>
      {'primitive': '_StubAssertion', 'params': <String, Object?>{}};
}

void main() {
  group('ScenarioBuilder', () {
    test('role(...) declares a role and stores its full binding', () {
      final scn = scenario('roles', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.role(2, site: 'B', kind: RoleKind.phone, deviceId: 'phone-2');
      });

      expect(scn.roles.keys, unorderedEquals(<int>[1, 2]));
      expect(
        scn.roles[1],
        const Role(id: 1, site: 'A', kind: RoleKind.sim),
      );
      expect(
        scn.roles[2],
        const Role(
          id: 2,
          site: 'B',
          kind: RoleKind.phone,
          deviceId: 'phone-2',
        ),
      );
    });

    test('steps preserve declaration order across seeds and at()s', () {
      final scn = scenario('order', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'X');
        s.at(seconds: 1).parallel(<RoleAction>[
          s.role(1).editPatient('P1', firstName: 'X1'),
        ]);
        s.at(seconds: 5).parallel(<RoleAction>[
          s.role(1).editPatient('P1', firstName: 'X2'),
        ]);
      });

      expect(
        scn.steps.map((ScenarioStep st) => st.at).toList(),
        <Duration>[
          Duration.zero,
          const Duration(seconds: 1),
          const Duration(seconds: 5),
        ],
      );
    });

    test('seed(role:) registers actions at T+0 with the right role/fields',
        () {
      final scn = scenario('seed', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'X');
      });

      expect(scn.steps, hasLength(1));
      final seedStep = scn.steps.single;
      expect(seedStep.at, Duration.zero);
      expect(seedStep.actions, hasLength(1));

      final action = seedStep.actions.single;
      expect(action, isA<CreatePatientAction>());
      final create = action as CreatePatientAction;
      expect(create.roleId, 1);
      expect(create.patientId, 'P1');
      expect(create.firstName, 'X');
    });

    test('at() supports both seconds and millis offsets', () {
      final scn = scenario('at-units', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.at(seconds: 3).parallel(<RoleAction>[
          s.role(1).createPatient(firstName: 'A'),
        ]);
        s.at(millis: 250).parallel(<RoleAction>[
          s.role(1).createPatient(firstName: 'B'),
        ]);
      });

      expect(scn.steps[0].at, const Duration(seconds: 3));
      expect(scn.steps[1].at, const Duration(milliseconds: 250));
    });

    test('parallel([...]) bundles multiple role actions into one step', () {
      final scn = scenario('parallel', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.role(2, site: 'B', kind: RoleKind.sim);
        s.at(seconds: 5).parallel(<RoleAction>[
          s.role(1).editPatient('P1', firstName: 'X1'),
          s.role(2).createPatient(firstName: 'Y'),
        ]);
      });

      expect(scn.steps, hasLength(1));
      final step = scn.steps.single;
      expect(step.at, const Duration(seconds: 5));
      expect(step.actions, hasLength(2));

      final first = step.actions[0];
      final second = step.actions[1];
      expect(first, isA<EditPatientAction>());
      final edit = first as EditPatientAction;
      expect(edit.roleId, 1);
      expect(edit.patientId, 'P1');
      expect(edit.firstName, 'X1');
      expect(second, isA<CreatePatientAction>());
      final create = second as CreatePatientAction;
      expect(create.roleId, 2);
      expect(create.patientId, isNull);
      expect(create.firstName, 'Y');
    });

    test('expect(...) registers assertions in declaration order', () {
      final a1 = _StubAssertion('first');
      final a2 = _StubAssertion('second');
      final scn = scenario('expectations', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.expect(a1);
        s.expect(a2);
      });

      expect(scn.expectations, hasLength(2));
      expect(scn.expectations[0], same(a1));
      expect(scn.expectations[1], same(a2));
      expect(scn.expectations.map((Assertion a) => a.name).toList(),
          <String>['first', 'second']);
    });

    test('role(..., joinAt: negative) throws ArgumentError', () {
      final b = scenario('neg', (s) {
        expect(
          () => s.role(1, site: 'A', kind: RoleKind.sim,
              joinAt: const Duration(seconds: -1)),
          throwsArgumentError,
        );
        // Need at least one valid declaration so scenario() doesn't fail
        // independently.
        s.role(2, site: 'A', kind: RoleKind.sim);
        s.seed(role: 2).createPatient(firstName: 'X');
      });
      expect(b.roles.containsKey(1), isFalse);
      expect(b.roles.containsKey(2), isTrue);
    });

    test('seed without a prior declaration throws StateError', () {
      expect(
        () => scenario('bad-seed', (s) {
          s.seed(role: 99); // never declared
        }),
        throwsStateError,
      );
    });

    test('scenario() returns a frozen Scenario whose lists are unmodifiable',
        () {
      final scn = scenario('frozen', (s) {
        s.role(1, site: 'A', kind: RoleKind.sim);
        s.seed(role: 1).createPatient(firstName: 'A');
        s.expect(_StubAssertion('x'));
      });

      // Identity: scenario() returns one and only one assembled object,
      // not a fresh build per access.
      expect(scn.name, 'frozen');
      expect(identical(scn.roles, scn.roles), isTrue);
      expect(identical(scn.steps, scn.steps), isTrue);
      expect(identical(scn.expectations, scn.expectations), isTrue);

      expect(
        () => scn.steps.add(ScenarioStep(
          at: Duration.zero,
          name: 'mutate',
          actions: const <RoleAction>[],
        )),
        throwsUnsupportedError,
      );
      expect(
        () => scn.roles[42] =
            const Role(id: 42, site: 'Z', kind: RoleKind.sim),
        throwsUnsupportedError,
      );
      expect(
        () => scn.expectations.add(_StubAssertion('mutate')),
        throwsUnsupportedError,
      );
    });
  });
}
