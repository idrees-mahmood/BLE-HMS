import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

WsRegister _reg(String site,
        {int simSlots = 2, List<String> phones = const []}) =>
    WsRegister(
      site: site,
      simSlots: simSlots,
      attachedPhones: phones,
      token: 'tok',
    );

void main() {
  group('RunRegistry', () {
    test('register adds a laptop addressable by site', () {
      final r = RunRegistry();
      r.register(_reg('A', simSlots: 3));
      expect(r.laptopFor('A')!.site, 'A');
      expect(r.laptopFor('A')!.simSlots, 3);
      expect(r.registeredSites, contains('A'));
    });

    test('unregister removes a laptop, leaving laptopFor() null', () {
      final r = RunRegistry();
      r.register(_reg('A'));
      r.unregister('A');
      expect(r.laptopFor('A'), isNull);
      expect(r.registeredSites, isNot(contains('A')));
    });

    test('a duplicate register replaces the existing entry for that site', () {
      final r = RunRegistry();
      r.register(_reg('A', simSlots: 1));
      r.register(_reg('A', simSlots: 5, phones: ['p1']));
      expect(r.laptopFor('A')!.simSlots, 5);
      expect(r.laptopFor('A')!.attachedPhones, ['p1']);
      // Still a single entry — replace, not append.
      expect(r.registeredSites.where((s) => s == 'A'), hasLength(1));
    });

    test('laptopFor returns null for a site that never registered', () {
      final r = RunRegistry();
      r.register(_reg('A'));
      expect(r.laptopFor('B'), isNull);
    });

    test('markReady records readiness scoped to the (site, test_id) pair', () {
      final r = RunRegistry();
      r.markReady('A', 't1');
      r.markReady('B', 't1');
      r.markReady('A', 't2');
      expect(r.runFor('t1')!.isReady('A'), isTrue);
      expect(r.runFor('t1')!.isReady('B'), isTrue);
      // t2 only has A ready, not B.
      expect(r.runFor('t2')!.isReady('A'), isTrue);
      expect(r.runFor('t2')!.isReady('B'), isFalse);
      // A site that never marked ready under any test returns false.
      expect(r.runFor('t1')!.isReady('Z'), isFalse);
    });

    test('clearRun removes an ActiveRun without affecting registrations', () {
      final r = RunRegistry();
      r.register(_reg('A'));
      r.markReady('A', 't1');
      expect(r.runFor('t1'), isNotNull);
      r.clearRun('t1');
      expect(r.runFor('t1'), isNull);
      // Laptop is still registered.
      expect(r.laptopFor('A'), isNotNull);
    });

    group('RunRegistry.activeTestId', () {
      test('starts null', () {
        final r = RunRegistry();
        expect(r.activeTestId, isNull);
      });

      test('markRunActive sets the id', () {
        final r = RunRegistry();
        r.markRunActive('t1');
        expect(r.activeTestId, 't1');
      });

      test('markRunActive throws when one is already active', () {
        final r = RunRegistry();
        r.markRunActive('t1');
        expect(() => r.markRunActive('t2'), throwsStateError);
        expect(r.activeTestId, 't1');
      });

      test('markRunEnded clears the matching id', () {
        final r = RunRegistry();
        r.markRunActive('t1');
        r.markRunEnded('t1');
        expect(r.activeTestId, isNull);
      });

      test('markRunEnded throws when a different run is active', () {
        final r = RunRegistry();
        r.markRunActive('t1');
        expect(() => r.markRunEnded('t2'), throwsStateError);
        expect(r.activeTestId, 't1',
            reason: 'failed clear must leave the active id intact');
      });

      test('markRunEnded with no active run is a no-op', () {
        final r = RunRegistry();
        r.markRunEnded('t1');
        expect(r.activeTestId, isNull);
      });
    });

    test('register fires onChanged callback', () {
      var calls = 0;
      final r = RunRegistry(onChanged: () => calls++);
      r.register(WsRegister(
        token: 't', site: 'A', simSlots: 0, attachedPhones: [],
      ));
      expect(calls, 1);
    });

    test('unregister fires onChanged callback', () {
      var calls = 0;
      final r = RunRegistry(onChanged: () => calls++);
      r.register(WsRegister(
        token: 't', site: 'A', simSlots: 0, attachedPhones: [],
      ));
      calls = 0;
      r.unregister('A');
      expect(calls, 1);
    });

    test('markRunActive fires onChanged callback', () {
      var calls = 0;
      final r = RunRegistry(onChanged: () => calls++);
      r.markRunActive('t1');
      expect(calls, 1);
    });

    test('markRunEnded fires onChanged callback when something changed', () {
      var calls = 0;
      final r = RunRegistry(onChanged: () => calls++);
      r.markRunActive('t1');
      calls = 0;
      r.markRunEnded('t1');
      expect(calls, 1);
    });
  });
}
