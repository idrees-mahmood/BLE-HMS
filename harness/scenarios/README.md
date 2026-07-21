# harness_scenarios

Pure-Dart scenario DSL and assertion engine for the test harness. Lives
alongside `harness/shared` and `harness/director`; depends on neither
Flutter nor BLE.

## Purpose

A scenario is a declarative description of:

1. **Roles** — who participates (sim phones, real phones, ESP32 nodes).
2. **Steps** — what each role does, anchored to wall-clock offsets.
3. **Expectations** — `Assertion`s evaluated against the sealed
   `events_{test_id}.db` once the test ends.

`ScenarioRunner` turns a scenario into a wall-clock-anchored timeline.
`AssertionRunner` evaluates the expectations and writes structured
results back into the same SQLite as `event_type='assertion'` rows.

## Authoring a scenario

```dart
import 'package:harness_scenarios/scenarios.dart';

final demo = scenario('two-site-edit-edit', (s) {
  s.role(1, site: 'A', kind: RoleKind.sim);
  s.role(2, site: 'B', kind: RoleKind.sim);

  s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'X');

  s.at(seconds: 5).parallel([
    s.role(1).editPatient('P1', firstName: 'X1'),
    s.role(2).createPatient(firstName: 'Y'),
  ]);

  s.expect(s.convergesWithin(const Duration(seconds: 60)));
  s.expect(s.allRolesAgree(table: 'patient'));
  s.expect(s.noDataLoss());
});
```

## Running the timeline

```dart
final runner = ScenarioRunner(
  scenario: demo,
  anchorWallTimeMs: DateTime.now().millisecondsSinceEpoch,
  roleRuntime: (id) => myRuntimeFor(id), // VirtualPhone adapter, etc.
);
await runner.start();
```

Tests use `package:fake_async` and pass `now: () => fa.elapsed.inMilliseconds`
to drive the timeline deterministically without sleeping.

## Evaluating assertions

```dart
final db = sqlite3.open('events_$testId.db');
final results = AssertionRunner(db: db, testId: testId).run(demo.expectations);
db.dispose();
```

Each result is also persisted as an `assertion` row so the Phase 5
report renderer surfaces it uniformly with the rest of the timeline.

## Built-in primitives

`convergesWithin`, `allRolesAgree`, `rowConverges`, `noDataLoss`,
`endToEndLatencyP99`, `noLamportRegressions`, `messageCountBelow`,
`tombstoneWins`, `noStuckFullResend` — each available as a `s.<name>(...)`
sugar method on the builder.
