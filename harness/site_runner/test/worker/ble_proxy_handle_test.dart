// harness/site_runner/test/worker/ble_proxy_handle_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/worker/ble_proxy_handle.dart';

void main() {
  group('BleProxyHandle', () {
    test('reads port from port-file after binary writes it', () async {
      // Write a fake port-file and assert pollPortFile returns the number.
      final tmp = await Directory.systemTemp.createTemp('proxy-test');
      addTearDown(() => tmp.delete(recursive: true));
      final pf = '${tmp.path}/port.txt';
      // Simulate proxy writing the port after a 200ms delay.
      Future<void>.delayed(const Duration(milliseconds: 200), () async {
        await File(pf).writeAsString('54321\n');
      });
      final port = await pollPortFile(pf,
          timeout: const Duration(seconds: 2));
      expect(port, 54321);
    });

    test('pollPortFile times out if file never appears', () async {
      final tmp = await Directory.systemTemp.createTemp('proxy-test');
      addTearDown(() => tmp.delete(recursive: true));
      expect(
        () => pollPortFile('${tmp.path}/never.txt',
            timeout: const Duration(milliseconds: 200)),
        throwsA(isA<TimeoutException>()),
      );
    });
  });
}
