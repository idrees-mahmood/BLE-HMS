// test/mesh/core/report_printer.dart
import 'dart:convert';

import 'convergence_report.dart';

class ReportPrinter {
  static String formatText({
    required String scenarioName,
    required String config,
    required ConvergenceReport convergence,
    IntegrityReport? integrity,
    List<String> seedLog = const [],
    List<String> syncLog = const [],
  }) {
    final buf = StringBuffer();
    final divider = '=' * 63;

    buf.writeln(divider);
    buf.writeln('  HMS Mesh Test - $scenarioName ($config)');
    buf.writeln(divider);
    buf.writeln();

    // Phase 1: Seed
    if (seedLog.isNotEmpty) {
      buf.writeln('Phase 1: Seed data');
      for (final line in seedLog) {
        buf.writeln('  $line');
      }
      buf.writeln();
    }

    // Phase 2: Sync
    if (syncLog.isNotEmpty) {
      buf.writeln('Phase 2: Sync');
      for (final line in syncLog) {
        buf.writeln('  $line');
      }
      buf.writeln();
    }

    // Phase 3: Convergence table
    buf.writeln('Phase 3: Verify convergence');
    _writeTable(buf, convergence.snapshots);
    buf.writeln();

    if (convergence.mismatches.isNotEmpty) {
      buf.writeln('  MISMATCHES:');
      for (final m in convergence.mismatches) {
        buf.writeln('    - $m');
      }
      buf.writeln();
    }

    if (convergence.conflicts.isNotEmpty) {
      buf.writeln('Phase 3b: Conflict detail');
      for (final c in convergence.conflicts) {
        buf.writeln('  ${c.recordType} ${c.recordId}: '
            '${c.winnerDeviceId} beats ${c.loserDeviceId} (${c.rule})');
      }
      buf.writeln();
    }

    // Phase 4: Integrity
    if (integrity != null) {
      buf.writeln('Phase 4: Data integrity');
      buf.writeln('  Total unique records created: ${integrity.totalUniqueRecords}');
      buf.writeln('  All phones have all records: ${integrity.passed ? "PASS" : "FAIL"}');
      if (integrity.missingRecords.isNotEmpty) {
        buf.writeln('  Missing: ${integrity.missingRecords.length}');
      }
      if (integrity.phantomRecords.isNotEmpty) {
        buf.writeln('  Phantoms: ${integrity.phantomRecords.length}');
      }
      buf.writeln();
    }

    // Footer
    final result = convergence.passed ? 'PASS' : 'FAIL';
    buf.writeln('  RESULT: $result');
    buf.writeln('  Duration: ${convergence.totalDuration.inMilliseconds}ms '
        '| Messages: ${convergence.totalMessagesExchanged} '
        '| Conflicts: ${convergence.conflicts.length}');
    buf.writeln(divider);

    return buf.toString();
  }

  static String formatJson({
    required String scenarioName,
    required ConvergenceReport convergence,
    IntegrityReport? integrity,
  }) {
    return const JsonEncoder.withIndent('  ').convert({
      'scenario': scenarioName,
      'passed': convergence.passed,
      'durationMs': convergence.totalDuration.inMilliseconds,
      'messagesExchanged': convergence.totalMessagesExchanged,
      'devices': convergence.snapshots.map((s) => <String, Object>{
        'deviceId': s.deviceId,
        'deviceName': s.deviceName,
        'patients': s.patientCount,
        'vitals': s.vitalCount,
        'records': s.recordCount,
      }).toList(),
      'mismatches': convergence.mismatches,
      if (integrity != null) 'integrity': {
        'passed': integrity.passed,
        'totalRecords': integrity.totalUniqueRecords,
        'missing': integrity.missingRecords,
        'phantoms': integrity.phantomRecords,
      },
    });
  }

  static void _writeTable(StringBuffer buf, List<DeviceSnapshot> snapshots) {
    buf.writeln('  +------------+----------+--------+---------+--------+');
    buf.writeln('  | Device     | Patients | Vitals | Records | Match? |');
    buf.writeln('  +------------+----------+--------+---------+--------+');
    final refP = snapshots.first.patientIds;
    final refV = snapshots.first.vitalIds;
    final refR = snapshots.first.recordIds;
    for (final s in snapshots) {
      final match = s.patientIds.containsAll(refP) &&
              refP.containsAll(s.patientIds) &&
              s.vitalIds.containsAll(refV) &&
              refV.containsAll(s.vitalIds) &&
              s.recordIds.containsAll(refR) &&
              refR.containsAll(s.recordIds);
      buf.writeln('  | ${s.deviceName.padRight(10)} '
          '| ${s.patientCount.toString().padLeft(8)} '
          '| ${s.vitalCount.toString().padLeft(6)} '
          '| ${s.recordCount.toString().padLeft(7)} '
          '| ${match ? "PASS" : "FAIL"}   |');
    }
    buf.writeln('  +------------+----------+--------+---------+--------+');
  }
}
