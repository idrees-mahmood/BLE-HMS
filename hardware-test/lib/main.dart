// hardware-test/lib/main.dart
//
// Hardware-in-the-loop test harness for the HMS mesh protocol.
//
// Runs on macOS. Creates N virtual phones (each with its own in-memory
// Drift DB, real SyncEngine, real ConflictResolver) and has them all
// connect to a real ESP32 relay over the Mac's Bluetooth hardware.
//
// Usage:
//   cd hardware-test
//   flutter run -d macos
//
// Requires a powered-on ESP32 flashed with the `relay` firmware,
// advertising service UUID a1b2c3d4-e5f6-7890-abcd-ef1234567890. Your
// real iPhone running the HMS app can also connect to the same ESP32
// for a mixed real-plus-virtual multi-endpoint test.

import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/testing/virtual_phone.dart';
import 'package:universal_ble/universal_ble.dart';

import 'mac_ble_transport.dart';

void main() {
  // Each VirtualPhone legitimately owns its own in-memory AppDatabase,
  // so Drift's default "multiple databases" warning is expected noise.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  runApp(const HardwareTestApp());
}

class HardwareTestApp extends StatelessWidget {
  const HardwareTestApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HMS Hardware Test Harness',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1565C0)),
        useMaterial3: true,
      ),
      home: const HardwareTestScreen(),
    );
  }
}

class HardwareTestScreen extends StatefulWidget {
  const HardwareTestScreen({super.key});

  @override
  State<HardwareTestScreen> createState() => _HardwareTestScreenState();
}

class _HardwareTestScreenState extends State<HardwareTestScreen> {
  final List<BleDevice> _discovered = [];
  final List<String> _log = [];
  final ScrollController _logController = ScrollController();

  BleDevice? _selectedEsp32;
  int _phoneCount = 2;
  bool _scanning = false;
  bool _running = false;
  final List<VirtualPhone> _phones = [];

  @override
  void initState() {
    super.initState();
    UniversalBle.onAvailabilityChange = (state) {
      _logLine('[BLE] availability: $state');
    };
  }

  void _logLine(String line) {
    final ts = DateTime.now().toIso8601String().substring(11, 23);
    setState(() => _log.add('$ts  $line'));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logController.hasClients) {
        _logController.animateTo(
          _logController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 80),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _startScan() async {
    setState(() {
      _discovered.clear();
      _scanning = true;
    });
    _logLine('[SCAN] Starting BLE scan for ESP32 relay...');

    UniversalBle.onScanResult = (device) {
      if (_discovered.any((d) => d.deviceId == device.deviceId)) return;
      setState(() => _discovered.add(device));
      _logLine('[SCAN] Found: ${device.name ?? "(unknown)"} '
          '(${device.deviceId})');
    };

    try {
      await UniversalBle.startScan(
        scanFilter: ScanFilter(
          withServices: ['a1b2c3d4-e5f6-7890-abcd-ef1234567890'],
        ),
      );
      // Auto-stop after 10 seconds so the UI doesn't hang.
      Timer(const Duration(seconds: 10), () async {
        if (_scanning) {
          await UniversalBle.stopScan();
          if (mounted) setState(() => _scanning = false);
          _logLine('[SCAN] Stopped (10s timeout)');
        }
      });
    } catch (e) {
      _logLine('[SCAN] Failed: $e');
      setState(() => _scanning = false);
    }
  }

  /// Stress-test scenario: one virtual phone creates a patient, then
  /// makes 10–20 random edits over ~60 s with random delays. Real iPhone
  /// or Android handsets tethered to the same ESP32 should reflect every
  /// edit within a few seconds. Operator validates by inspecting those
  /// devices.
  Future<void> _runFuzzTest() async {
    if (_selectedEsp32 == null) {
      _logLine('[FUZZ] Select an ESP32 first');
      return;
    }
    setState(() => _running = true);
    final target = _selectedEsp32!;
    _logLine('=' * 50);
    _logLine('[FUZZ] Starting Add + Edit fuzz (60 s, 10–20 edits)');

    // Single virtual phone that drives the writes.
    final id = UuidGenerator.generate();
    const name = 'V-Phone-Fuzz';
    final transport = MacBleTransport(
      localDeviceId: id,
      localDeviceName: name,
      targetDeviceId: target.deviceId,
    );
    final phone = VirtualPhone(
      deviceId: id,
      deviceName: name,
      transport: transport,
    );
    await phone.setup();
    _phones.add(phone);

    try {
      await phone.transport.connectToPeer(target.deviceId);
      _logLine('[FUZZ] $name connected; creating patient');
      final patient = await phone.createPatient(
        firstName: 'Fuzz',
        lastName: 'Subject',
      );
      _logLine('[FUZZ] Patient ${patient.patientId} created');
      await phone.syncWith(target.deviceId);

      final rng = math.Random();
      final start = DateTime.now();
      final editCount = 10 + rng.nextInt(11); // 10..20
      _logLine('[FUZZ] Performing $editCount random edits over ~60 s');

      for (var i = 0; i < editCount; i++) {
        // Random delay 2–15 s (clamped if total runtime would exceed 60 s).
        final remaining = const Duration(seconds: 60) -
            DateTime.now().difference(start);
        if (remaining.inMilliseconds <= 0) break;
        final delay = Duration(
          milliseconds: math.min(
            (2000 + rng.nextInt(13000)),
            remaining.inMilliseconds,
          ),
        );
        await Future<void>.delayed(delay);

        // Pick a random edit shape.
        final pick = rng.nextInt(3);
        switch (pick) {
          case 0:
            await phone.editPatient(patient.patientId,
                firstName: 'Fuzz-${rng.nextInt(1000)}');
            _logLine('[FUZZ] #${i + 1} firstName edit');
          case 1:
            await phone.createVital(
              patientId: patient.patientId,
              heartRate: 60 + rng.nextInt(60),
              temperature: 36.0 + rng.nextDouble() * 3,
            );
            _logLine('[FUZZ] #${i + 1} vital sample');
          case 2:
            await phone.editPatient(patient.patientId,
                lastName: 'V-${rng.nextInt(1000)}');
            _logLine('[FUZZ] #${i + 1} lastName edit');
        }

        // Trigger an outbound flush so each edit propagates promptly.
        try {
          await phone.syncWith(target.deviceId);
        } catch (e) {
          _logLine('[FUZZ] sync after edit failed: $e');
        }
      }

      _logLine('[FUZZ] Done. Verify on real iPhone/Android that every '
          'edit appeared within ~5 s.');
    } catch (e, st) {
      _logLine('[FUZZ] FAILED: $e');
      _logLine(st.toString().split('\n').take(3).join('\n'));
    } finally {
      _logLine('=' * 50);
      try {
        await phone.teardown();
      } catch (_) {}
      _phones.remove(phone);
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _runConvergenceTest() async {
    if (_selectedEsp32 == null) {
      _logLine('[TEST] Select an ESP32 first');
      return;
    }

    setState(() => _running = true);
    final target = _selectedEsp32!;
    _logLine('=' * 50);
    _logLine('[TEST] Starting convergence with $_phoneCount virtual phone(s)');
    _logLine('[TEST] Target ESP32: ${target.name} (${target.deviceId})');

    // 1. Create virtual phones.
    for (var i = 0; i < _phoneCount; i++) {
      final id = UuidGenerator.generate();
      final name = 'V-Phone-${i + 1}';
      final transport = MacBleTransport(
        localDeviceId: id,
        localDeviceName: name,
        targetDeviceId: target.deviceId,
      );
      final phone = VirtualPhone(
        deviceId: id,
        deviceName: name,
        transport: transport,
      );
      await phone.setup();
      _phones.add(phone);
      _logLine('[TEST] Created $name');
    }

    // 2. Connect each to the ESP32.
    for (final phone in _phones) {
      try {
        await phone.transport.connectToPeer(target.deviceId);
        _logLine('[TEST] ${phone.deviceName} connected');
      } catch (e) {
        _logLine('[TEST] ${phone.deviceName} connect FAILED: $e');
      }
    }

    await Future<void>.delayed(const Duration(seconds: 2));

    // 3. Each phone creates one patient.
    for (var i = 0; i < _phones.length; i++) {
      await _phones[i].createPatient(
        firstName: 'Mac-V${i + 1}',
        lastName: 'Patient',
      );
      _logLine('[TEST] ${_phones[i].deviceName} created a patient');
    }

    // 4. First sync round.
    for (final phone in _phones) {
      try {
        _logLine('[TEST] ${phone.deviceName} syncing...');
        final summary = await phone.syncWith(target.deviceId);
        _logLine('[TEST] ${phone.deviceName} sent=${summary.recordsSent} '
            'recv=${summary.recordsReceived}');
      } catch (e) {
        _logLine('[TEST] ${phone.deviceName} sync FAILED: $e');
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }

    // 5. Second sync round — catches queued messages from the first round.
    _logLine('[TEST] Second sync round (propagate queued)...');
    for (final phone in _phones) {
      try {
        await phone.syncWith(target.deviceId);
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(seconds: 2));

    // 6. Verify convergence.
    _logLine('[TEST] --- Verification ---');
    var allPassed = true;
    for (final phone in _phones) {
      final patients = await phone.allPatients();
      final names = patients.map((p) => p.firstName).toList()..sort();
      _logLine('[TEST] ${phone.deviceName}: ${patients.length} patient(s) '
          '$names');
      if (patients.length < _phones.length) allPassed = false;
    }

    _logLine(allPassed
        ? '[TEST] RESULT: PASS — all virtual phones converged'
        : '[TEST] RESULT: PARTIAL — not all patients propagated');
    _logLine('[TEST] Note: a real iPhone on the same ESP32 would also '
        'receive these records.');
    _logLine('=' * 50);

    // 7. Teardown.
    for (final phone in _phones) {
      await phone.teardown();
    }
    _phones.clear();

    setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('HMS Hardware Test Harness'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _scanning || _running ? null : _startScan,
                  icon: const Icon(Icons.bluetooth_searching),
                  label: Text(_scanning ? 'Scanning...' : 'Scan for ESP32'),
                ),
                const SizedBox(width: 16),
                const Text('Phones: '),
                DropdownButton<int>(
                  value: _phoneCount,
                  items: [1, 2, 3, 4, 5]
                      .map((n) => DropdownMenuItem(
                            value: n,
                            child: Text('$n'),
                          ))
                      .toList(),
                  onChanged: _running
                      ? null
                      : (v) {
                          if (v != null) setState(() => _phoneCount = v);
                        },
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: _running || _selectedEsp32 == null
                      ? null
                      : _runConvergenceTest,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(_running ? 'Running...' : 'Run Convergence'),
                ),
                const SizedBox(width: 16),
                FilledButton.icon(
                  onPressed: _running || _selectedEsp32 == null
                      ? null
                      : _runFuzzTest,
                  icon: const Icon(Icons.shuffle),
                  label: const Text('Add + Edit Fuzz'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Discovered ESP32 devices:',
                style: Theme.of(context).textTheme.titleSmall),
            SizedBox(
              height: 120,
              child: _discovered.isEmpty
                  ? const Center(
                      child: Text('No devices. Click "Scan for ESP32".'),
                    )
                  : ListView.builder(
                      itemCount: _discovered.length,
                      itemBuilder: (_, i) {
                        final d = _discovered[i];
                        return ListTile(
                          leading: Icon(
                            _selectedEsp32?.deviceId == d.deviceId
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                          ),
                          title: Text(d.name ?? '(unknown)'),
                          subtitle: Text(d.deviceId),
                          onTap: _running
                              ? null
                              : () => setState(() => _selectedEsp32 = d),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 16),
            const Divider(),
            Text('Log:', style: Theme.of(context).textTheme.titleSmall),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: ListView.builder(
                  controller: _logController,
                  itemCount: _log.length,
                  itemBuilder: (_, i) => Text(
                    _log[i],
                    style: const TextStyle(
                      fontFamily: 'Menlo',
                      fontSize: 11,
                      color: Colors.greenAccent,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
