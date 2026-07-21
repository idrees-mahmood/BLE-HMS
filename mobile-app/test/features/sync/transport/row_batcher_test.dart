import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/transport/row_batcher.dart';

/// A row whose encoded size is dominated by [pad] filler bytes, so tests can
/// dial the per-row byte cost precisely.
Map<String, dynamic> _row(String id, {int pad = 0}) => {
      'recordId': id,
      'data': 'x' * pad,
    };

/// Mirror of the batcher's size accounting so a test can assert the invariant.
int _batchBytes(List<Map<String, dynamic>> batch, int overhead) =>
    overhead +
    batch.fold<int>(0, (sum, r) => sum + jsonEncode(r).length + 1);

void main() {
  group('byteBoundedBatches', () {
    test('empty input yields no batches', () {
      expect(byteBoundedBatches(const []), isEmpty);
    });

    test('rows that fit the budget ship as a single batch', () {
      final rows = [for (var i = 0; i < 3; i++) _row('r$i', pad: 50)];
      final batches =
          byteBoundedBatches(rows, maxBytes: 3000, overheadBytes: 600);
      expect(batches.length, 1);
      expect(batches.single.length, 3);
    });

    test('splits so no multi-row batch exceeds the budget, order preserved', () {
      const maxBytes = 3000;
      const overhead = 600;
      // ~520 bytes/row encoded → roughly 4 rows per 3 KB budget.
      final rows = [for (var i = 0; i < 20; i++) _row('r$i', pad: 480)];

      final batches = byteBoundedBatches(rows,
          maxBytes: maxBytes, overheadBytes: overhead);

      expect(batches.length, greaterThan(1));
      // The hard invariant: every batch carrying more than one row stays
      // under the byte budget (a lone oversized row is the only exception).
      for (final b in batches) {
        if (b.length > 1) {
          expect(_batchBytes(b, overhead), lessThanOrEqualTo(maxBytes));
        }
      }
      // No row dropped or reordered.
      final flat =
          batches.expand((b) => b).map((r) => r['recordId']).toList();
      expect(flat, [for (var i = 0; i < 20; i++) 'r$i']);
    });

    test('a single row larger than the budget still ships alone (never dropped)',
        () {
      final rows = [_row('huge', pad: 6000)];
      final batches =
          byteBoundedBatches(rows, maxBytes: 3000, overheadBytes: 600);
      expect(batches.length, 1);
      expect(batches.single.single['recordId'], 'huge');
    });

    test('an oversized row forces a flush of the in-progress batch first', () {
      // Two small rows, then a giant one: the giant must not be merged onto
      // the small batch (that would blow the budget) — it gets its own batch.
      final rows = [
        _row('a', pad: 100),
        _row('b', pad: 100),
        _row('huge', pad: 6000),
        _row('c', pad: 100),
      ];
      final batches =
          byteBoundedBatches(rows, maxBytes: 3000, overheadBytes: 600);
      // a,b together; huge alone; c after.
      expect(batches.map((b) => b.map((r) => r['recordId']).toList()).toList(), [
        ['a', 'b'],
        ['huge'],
        ['c'],
      ]);
    });
  });
}
