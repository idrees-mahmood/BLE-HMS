// test/mesh_cli.dart
import 'dart:io';

import 'package:hms_offline/testing/fault_config.dart';
import 'package:hms_offline/testing/report_printer.dart';
import 'package:hms_offline/testing/test_mesh.dart';

Future<void> main(List<String> args) async {
  final config = _parseArgs(args);

  // ignore: avoid_print
  print('HMS Mesh Test Suite');
  // ignore: avoid_print
  print('Config: ${config.scenario} | phones=${config.phones} '
      '| dropRate=${config.dropRate} | format=${config.format}');
  // ignore: avoid_print
  print('');

  final scenarios = config.scenario == 'all'
      ? [
          'convergence',
          'conflict',
          'tombstone',
          'partition',
          'lamport',
          'scale'
        ]
      : [config.scenario];

  var allPassed = true;

  for (final scenario in scenarios) {
    final passed = await _runScenario(scenario, config);
    if (!passed) allPassed = false;
  }

  exit(allPassed ? 0 : 1);
}

Future<bool> _runScenario(String scenario, _CliConfig config) async {
  switch (scenario) {
    case 'convergence':
      return _runConvergence(config);
    case 'conflict':
      return _runConflict(config);
    case 'tombstone':
      return _runTombstone(config);
    case 'partition':
      return _runPartition(config);
    case 'lamport':
      return _runLamport(config);
    case 'scale':
      return _runScale(config);
    default:
      // ignore: avoid_print
      print('Unknown scenario: $scenario');
      return false;
  }
}

Future<bool> _runConvergence(_CliConfig config) async {
  final mesh = TestMesh(
    virtualPhoneCount: config.phones,
    useRelay: true,
    faultConfig: FaultConfig(dropRate: config.dropRate),
  );
  await mesh.setup();

  for (var i = 0; i < mesh.phoneCount; i++) {
    await mesh
        .phone(i)
        .createPatient(firstName: 'Patient-$i', lastName: 'Test');
  }

  await mesh.syncAll();
  await mesh.syncAll();

  final report = await mesh.verifyConvergence();
  final integrity = await mesh.verifyIntegrity();

  if (config.format == 'json') {
    // ignore: avoid_print
    print(ReportPrinter.formatJson(
      scenarioName: 'Convergence',
      convergence: report,
      integrity: integrity,
    ));
  } else {
    // ignore: avoid_print
    print(ReportPrinter.formatText(
      scenarioName: 'Convergence',
      config: '${config.phones} virtual phones + relay',
      convergence: report,
      integrity: integrity,
    ));
  }

  await mesh.teardown();
  return report.passed && integrity.passed;
}

Future<bool> _runConflict(_CliConfig config) async {
  final mesh = TestMesh(virtualPhoneCount: 2, useRelay: true);
  await mesh.setup();

  final patient = await mesh
      .phone(0)
      .createPatient(firstName: 'Original', lastName: 'Name');
  await mesh.syncAll();
  await mesh.syncAll();

  for (var i = 0; i < 5; i++) {
    mesh.phone(0).clock.tick();
  }
  await mesh.phone(0).editPatient(patient.patientId, firstName: 'Alice');
  await mesh.phone(1).editPatient(patient.patientId, firstName: 'Bob');

  await mesh.syncAll();
  await mesh.syncAll();

  final p0 = await mesh.phone(0).allPatients();
  final p1 = await mesh.phone(1).allPatients();
  final name0 =
      p0.firstWhere((p) => p.patientId == patient.patientId).firstName;
  final name1 =
      p1.firstWhere((p) => p.patientId == patient.patientId).firstName;
  final passed = name0 == name1 && name0 == 'Alice';

  // ignore: avoid_print
  print(passed
      ? 'Conflict test: PASS (Alice wins)'
      : 'Conflict test: FAIL ($name0 vs $name1)');
  await mesh.teardown();
  return passed;
}

Future<bool> _runTombstone(_CliConfig config) async {
  final mesh = TestMesh(virtualPhoneCount: 2, useRelay: true);
  await mesh.setup();

  final patient = await mesh
      .phone(0)
      .createPatient(firstName: 'Doomed', lastName: 'Patient');
  await mesh.syncAll();
  await mesh.syncAll();

  await mesh.phone(0).deletePatient(patient.patientId);
  for (var i = 0; i < 50; i++) {
    mesh.phone(1).clock.tick();
  }
  await mesh.phone(1).editPatient(patient.patientId, firstName: 'Updated');

  await mesh.syncAll();
  await mesh.syncAll();

  final p0 = await mesh.phone(0).allPatients();
  final p1 = await mesh.phone(1).allPatients();
  final passed = p0.where((p) => p.patientId == patient.patientId).isEmpty &&
      p1.where((p) => p.patientId == patient.patientId).isEmpty;

  // ignore: avoid_print
  print(passed ? 'Tombstone test: PASS' : 'Tombstone test: FAIL');
  await mesh.teardown();
  return passed;
}

Future<bool> _runPartition(_CliConfig config) async {
  final mesh = TestMesh(virtualPhoneCount: 6, useRelay: true);
  await mesh.setup();

  mesh.partition([0, 1, 2], [3, 4, 5]);
  await mesh.phone(0).createPatient(firstName: 'GroupA', lastName: 'One');
  await mesh.phone(3).createPatient(firstName: 'GroupB', lastName: 'One');
  await mesh.syncAll();
  await mesh.syncAll();

  mesh.healPartition();
  await mesh.syncAll();
  await mesh.syncAll();

  final report = await mesh.verifyConvergence();
  // ignore: avoid_print
  print(report.passed ? 'Partition test: PASS' : 'Partition test: FAIL');
  await mesh.teardown();
  return report.passed;
}

Future<bool> _runLamport(_CliConfig config) async {
  final mesh = TestMesh(
    virtualPhoneCount: 2,
    useRelay: true,
    faultConfig: const FaultConfig(reorderMessages: true),
  );
  await mesh.setup();

  await mesh.phone(0).createPatient(firstName: 'R1', lastName: 'First');
  await mesh.phone(0).createPatient(firstName: 'R2', lastName: 'Second');
  await mesh.phone(0).createPatient(firstName: 'R3', lastName: 'Third');

  await mesh.syncAll();
  await mesh.syncAll();

  final p1 = await mesh.phone(1).allPatients();
  final passed = p1.length == 3 && mesh.phone(1).lamportClockValue > 3;

  // ignore: avoid_print
  print(passed
      ? 'Lamport ordering test: PASS'
      : 'Lamport ordering test: FAIL (patients=${p1.length}, clock=${mesh.phone(1).lamportClockValue})');
  await mesh.teardown();
  return passed;
}

Future<bool> _runScale(_CliConfig config) async {
  final mesh = TestMesh(virtualPhoneCount: config.phones, useRelay: true);
  await mesh.setup();

  for (var p = 0; p < mesh.phoneCount; p++) {
    for (var i = 0; i < 50; i++) {
      await mesh
          .phone(p)
          .createPatient(firstName: 'P${p}_$i', lastName: 'Patient');
    }
  }

  for (var round = 0; round < 3; round++) {
    await mesh.syncAll();
  }

  final report = await mesh.verifyConvergence();
  if (config.format == 'json') {
    // ignore: avoid_print
    print(ReportPrinter.formatJson(scenarioName: 'Scale', convergence: report));
  } else {
    // ignore: avoid_print
    print(ReportPrinter.formatText(
      scenarioName: 'Scale',
      config: '${config.phones} phones x 50 patients',
      convergence: report,
    ));
  }

  await mesh.teardown();
  return report.passed;
}

class _CliConfig {
  final String scenario;
  final int phones;
  final double dropRate;
  final String format;

  _CliConfig({
    required this.scenario,
    required this.phones,
    required this.dropRate,
    required this.format,
  });
}

_CliConfig _parseArgs(List<String> args) {
  var scenario = 'all';
  var phones = 5;
  var dropRate = 0.0;
  var format = 'text';

  for (final arg in args) {
    if (arg.startsWith('--scenario=')) scenario = arg.split('=')[1];
    if (arg.startsWith('--phones=')) phones = int.parse(arg.split('=')[1]);
    if (arg.startsWith('--drop-rate=')) {
      dropRate = double.parse(arg.split('=')[1]);
    }
    if (arg.startsWith('--format=')) format = arg.split('=')[1];
  }

  return _CliConfig(
      scenario: scenario, phones: phones, dropRate: dropRate, format: format);
}
