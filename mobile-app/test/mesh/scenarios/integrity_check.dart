// test/mesh/scenarios/integrity_check.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/testing/test_mesh.dart';

/// Reusable post-condition: verify data integrity across all phones.
/// Call this at the end of any scenario test.
Future<void> verifyDataIntegrity(TestMesh mesh) async {
  final integrity = await mesh.verifyIntegrity();

  expect(integrity.passed, isTrue,
      reason: [
        if (integrity.missingRecords.isNotEmpty)
          'Missing: ${integrity.missingRecords.join(", ")}',
        if (integrity.phantomRecords.isNotEmpty)
          'Phantoms: ${integrity.phantomRecords.join(", ")}',
        if (integrity.duplicateRecords.isNotEmpty)
          'Duplicates: ${integrity.duplicateRecords.join(", ")}',
      ].join('\n'));
}
