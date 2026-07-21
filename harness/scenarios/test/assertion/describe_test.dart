import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('Assertion.describe()', () {
    test('ConvergesWithin', () {
      final d = ConvergesWithin(const Duration(seconds: 60)).describe();
      expect(d['primitive'], 'ConvergesWithin');
      expect((d['params']! as Map)['duration_ms'], 60000);
    });

    test('AllRolesAgree', () {
      final d = AllRolesAgree('users').describe();
      expect(d['primitive'], 'AllRolesAgree');
      expect((d['params']! as Map)['table'], 'users');
    });

    test('RowConverges', () {
      final d = RowConverges('row-123').describe();
      expect(d['primitive'], 'RowConverges');
      expect((d['params']! as Map)['row_id'], 'row-123');
    });

    test('EndToEndLatencyP99', () {
      final d = EndToEndLatencyP99(under: const Duration(milliseconds: 500))
          .describe();
      expect(d['primitive'], 'EndToEndLatencyP99');
      expect((d['params']! as Map)['under_ms'], 500);
    });

    test('MessageCountBelow', () {
      final d = MessageCountBelow(1000).describe();
      expect(d['primitive'], 'MessageCountBelow');
      expect((d['params']! as Map)['n'], 1000);
    });

    test('NoStuckFullResend', () {
      final d =
          NoStuckFullResend(within: const Duration(seconds: 30)).describe();
      expect(d['primitive'], 'NoStuckFullResend');
      expect((d['params']! as Map)['within_ms'], 30000);
    });

    test('MeshFanOutEfficiency', () {
      final d = MeshFanOutEfficiency(min: 2.5).describe();
      expect(d['primitive'], 'MeshFanOutEfficiency');
      expect((d['params']! as Map)['min_ratio'], 2.5);
    });

    test('AntiEntropyRoundCount', () {
      final d = AntiEntropyRoundCount(below: 10).describe();
      expect(d['primitive'], 'AntiEntropyRoundCount');
      expect((d['params']! as Map)['max_rounds'], 10);
    });

    test('BandwidthBudget', () {
      final d = BandwidthBudget(below: 50000).describe();
      expect(d['primitive'], 'BandwidthBudget');
      expect((d['params']! as Map)['max_bytes'], 50000);
    });

    test('PerTableConvergence', () {
      final d = PerTableConvergence('messages').describe();
      expect(d['primitive'], 'PerTableConvergence');
      expect((d['params']! as Map)['table'], 'messages');
    });

    test('DigestRoundCooldownObserved', () {
      final d =
          DigestRoundCooldownObserved(const Duration(milliseconds: 100))
              .describe();
      expect(d['primitive'], 'DigestRoundCooldownObserved');
      expect((d['params']! as Map)['cooldown_ms'], 100);
    });

    test('MerkleBandwidthRatio', () {
      final d = MerkleBandwidthRatio(ratio: 0.6, perRowEstimateBytes: 250)
          .describe();
      expect(d['primitive'], 'MerkleBandwidthRatio');
      expect((d['params']! as Map)['min_ratio'], 0.6);
      expect((d['params']! as Map)['per_row_estimate_bytes'], 250);
    });

    test('RippleDepthBound', () {
      final d = RippleDepthBound(bound: 5).describe();
      expect(d['primitive'], 'RippleDepthBound');
      expect((d['params']! as Map)['max_depth'], 5);
    });

    test('zero-param classes', () {
      for (final a in <Assertion>[
        NoDataLoss(),
        NoLamportRegressions(),
        TombstoneWins(),
        ConflictResolutionDeterminism(),
        TombstoneFinality(),
        DataUpdateOrderingPerSender(),
        NoBufferOverflow(),
        EditsLostlessness(),
      ]) {
        final d = a.describe();
        expect(d['primitive'], a.runtimeType.toString(),
            reason: '${a.runtimeType}');
        expect((d['params']! as Map).isEmpty, isTrue,
            reason: '${a.runtimeType} params should be empty');
      }
    });
  });
}
