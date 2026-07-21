import 'package:harness_scenarios/src/assertion/primitives.dart';
import 'package:harness_scenarios/src/builder/scenario_builder.dart';
import 'package:test/test.dart';

void main() {
  group('ScenarioBuilder primitive ergonomics', () {
    late ScenarioBuilder s;
    setUp(() => s = ScenarioBuilder());

    test('convergesWithin returns ConvergesWithin with the supplied window',
        () {
      final a = s.convergesWithin(const Duration(seconds: 60));
      expect(a, isA<ConvergesWithin>());
      expect((a as ConvergesWithin).window, const Duration(seconds: 60));
    });

    test('allRolesAgree returns AllRolesAgree with the supplied table', () {
      final a = s.allRolesAgree(table: 'vital_signs');
      expect(a, isA<AllRolesAgree>());
      expect((a as AllRolesAgree).table, 'vital_signs');
    });

    test('rowConverges returns RowConverges with the supplied id', () {
      final a = s.rowConverges('P42');
      expect(a, isA<RowConverges>());
      expect((a as RowConverges).rowId, 'P42');
    });

    test('noDataLoss returns NoDataLoss', () {
      expect(s.noDataLoss(), isA<NoDataLoss>());
    });

    test('endToEndLatencyP99 returns EndToEndLatencyP99 with budget', () {
      final a = s.endToEndLatencyP99(under: const Duration(seconds: 5));
      expect(a, isA<EndToEndLatencyP99>());
      expect((a as EndToEndLatencyP99).under, const Duration(seconds: 5));
    });

    test('noLamportRegressions returns NoLamportRegressions', () {
      expect(s.noLamportRegressions(), isA<NoLamportRegressions>());
    });

    test('messageCountBelow returns MessageCountBelow with limit', () {
      final a = s.messageCountBelow(100);
      expect(a, isA<MessageCountBelow>());
      expect((a as MessageCountBelow).limit, 100);
    });

    test('tombstoneWins returns TombstoneWins', () {
      expect(s.tombstoneWins(), isA<TombstoneWins>());
    });

    test('noStuckFullResend returns NoStuckFullResend with override window',
        () {
      final a = s.noStuckFullResend(within: const Duration(minutes: 1));
      expect(a, isA<NoStuckFullResend>());
      expect((a as NoStuckFullResend).within, const Duration(minutes: 1));
    });
  });
}
