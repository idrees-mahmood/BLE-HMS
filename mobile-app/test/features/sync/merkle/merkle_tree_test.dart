import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree.dart';

/// Helper: same `sha128(leftBytes || rightBytes)` the implementation
/// uses internally, replicated here so the test asserts the *expected*
/// shape of the internal hash rather than reading it back from the
/// production code path under test.
String _expectedInternal(String leftHex, String rightHex) {
  final bytes = <int>[
    ..._hexToBytes(leftHex),
    ..._hexToBytes(rightHex),
  ];
  return sha256.convert(bytes).toString().substring(0, 32);
}

List<int> _hexToBytes(String h) {
  final out = <int>[];
  for (var i = 0; i < h.length; i += 2) {
    out.add(int.parse(h.substring(i, i + 2), radix: 16));
  }
  return out;
}

MerkleLeaf _leaf(String id, int n) => MerkleLeaf(
      rowId: id,
      leafHash: n.toRadixString(16).padLeft(2, '0') * 16,
    );

void main() {
  group('MerkleTree.fromLeaves', () {
    test('empty tree → root = "", height = 0, leafCount = 0', () {
      final t = MerkleTree.fromLeaves(const []);
      expect(t.root, '');
      expect(t.rootHash, '');
      expect(t.height, 0);
      expect(t.leafCount, 0);
      expect(t.nodeAt(const []), '');
      expect(t.leafAt(0), isNull);
    });

    test('single-leaf tree: root == leaf hash, height = 1', () {
      final t = MerkleTree.fromLeaves([
        MerkleLeaf(rowId: 'P1', leafHash: 'aa' * 16),
      ]);
      expect(t.root, 'aa' * 16);
      expect(t.rootHash, 'aa' * 16);
      expect(t.height, 1);
      expect(t.leafCount, 1);
      expect(t.nodeAt(const []), 'aa' * 16);
      // Path past the leaf is treated as the leaf itself.
      expect(t.nodeAt(const [0]), 'aa' * 16);
    });

    test('two-leaf tree: root = sha128(leaf0 ++ leaf1)', () {
      final t = MerkleTree.fromLeaves([
        MerkleLeaf(rowId: 'P1', leafHash: 'aa' * 16),
        MerkleLeaf(rowId: 'P2', leafHash: 'bb' * 16),
      ]);
      expect(t.height, 1);
      expect(t.leafCount, 2);
      expect(t.nodeAt(const [0]), 'aa' * 16);
      expect(t.nodeAt(const [1]), 'bb' * 16);
      expect(t.root, _expectedInternal('aa' * 16, 'bb' * 16));
      expect(t.root.length, 32);
    });

    test('three-leaf tree: odd-leaf rightmost promoted unchanged', () {
      // Per the documented convention: odd-width levels promote the
      // rightmost element. Level 0: [aa, bb, cc]. Level 1: [sha(aa+bb), cc].
      // Level 2: [sha(sha(aa+bb) + cc)].
      final t = MerkleTree.fromLeaves([
        MerkleLeaf(rowId: 'P1', leafHash: 'aa' * 16),
        MerkleLeaf(rowId: 'P2', leafHash: 'bb' * 16),
        MerkleLeaf(rowId: 'P3', leafHash: 'cc' * 16),
      ]);
      expect(t.height, 2);
      expect(t.leafCount, 3);
      // The left subtree at depth 2 covers leaves 0 and 1.
      expect(t.nodeAt(const [0, 0]), 'aa' * 16);
      expect(t.nodeAt(const [0, 1]), 'bb' * 16);
      // The right subtree is the promoted leaf 2.
      expect(t.nodeAt(const [1]), 'cc' * 16);
      // Past the right edge → empty subtree sentinel.
      expect(t.nodeAt(const [1, 1]), '');
      // And the root chains through the promote.
      final l1 = _expectedInternal('aa' * 16, 'bb' * 16);
      expect(t.nodeAt(const [0]), l1);
      expect(t.root, _expectedInternal(l1, 'cc' * 16));
    });

    test('nodeAt([]) returns root, nodeAt([0]) returns left child', () {
      final t = MerkleTree.fromLeaves([
        for (var i = 0; i < 4; i++) _leaf('P$i', i + 1),
      ]);
      expect(t.nodeAt(const []), t.root);
      final left = _expectedInternal(
          '01' * 16, '02' * 16); // leaves 0+1 paired
      expect(t.nodeAt(const [0]), left);
    });

    test('nodeAt(out-of-range path) returns ""', () {
      final t = MerkleTree.fromLeaves([
        MerkleLeaf(rowId: 'P1', leafHash: 'aa' * 16),
        MerkleLeaf(rowId: 'P2', leafHash: 'bb' * 16),
      ]);
      // [1, 1] descends past the right leaf — undefined sibling.
      // height=1, level above leaves doesn't exist beyond a single bit.
      // The path [0, 0] would land below a leaf — returns the leaf itself
      // (paths beyond the leaf level are coerced to the leaf hash).
      // For genuine "out of range" within the tree, an odd-promote ancestor
      // is the clearest case; the three-leaf test already covers that.
      // Here we verify a 4-leaf tree where [0,0,1,0] runs off the bottom.
      final big = MerkleTree.fromLeaves([
        for (var i = 0; i < 4; i++) _leaf('P$i', i + 1),
      ]);
      // Past the leaf — coerced to the leaf hash (documented convention).
      expect(big.nodeAt(const [0, 0, 0]), '01' * 16);
      // Walk into an empty subtree of an odd tree.
      final odd = MerkleTree.fromLeaves([
        _leaf('P0', 1),
        _leaf('P1', 2),
        _leaf('P2', 3),
      ]);
      expect(odd.nodeAt(const [1, 1]), '');
      // And the unused `t` above still works for completeness.
      expect(t.nodeAt(const [0]), 'aa' * 16);
    });

    test('leafAt(i) returns the i-th leaf and null past the end', () {
      final t = MerkleTree.fromLeaves([
        _leaf('P0', 1),
        _leaf('P1', 2),
        _leaf('P2', 3),
      ]);
      expect(t.leafAt(0)?.rowId, 'P0');
      expect(t.leafAt(1)?.rowId, 'P1');
      expect(t.leafAt(2)?.rowId, 'P2');
      expect(t.leafAt(3), isNull);
      expect(t.leafAt(-1), isNull);
    });

    test('determinism: same input → identical tree', () {
      final leaves = List.generate(
          16,
          (i) => MerkleLeaf(
              rowId: 'P${i.toString().padLeft(2, "0")}',
              leafHash: i.toRadixString(16).padLeft(2, '0') * 16));
      final t1 = MerkleTree.fromLeaves(leaves);
      final t2 = MerkleTree.fromLeaves(leaves);
      expect(t1.root, t2.root);
      expect(t1.height, t2.height);
      expect(t1.leafCount, t2.leafCount);
    });

    test(
        'one differing row → identical root prefix until divergence point',
        () {
      // 4 leaves on each side, but leaf #2 (index 2) differs. Both trees
      // share nodeAt([0]) (left subtree over leaves 0+1) but diverge at
      // nodeAt([1]) (right subtree over leaves 2+3). The root therefore
      // differs but the left subtree's hash matches — which is exactly
      // what the walk protocol exploits to bisect.
      final base = [for (var i = 0; i < 4; i++) _leaf('P$i', i + 1)];
      final mutated = [
        base[0],
        base[1],
        MerkleLeaf(rowId: 'P2', leafHash: 'ff' * 16),
        base[3],
      ];
      final t1 = MerkleTree.fromLeaves(base);
      final t2 = MerkleTree.fromLeaves(mutated);
      expect(t1.root, isNot(equals(t2.root)));
      // Left subtree is identical.
      expect(t1.nodeAt(const [0]), t2.nodeAt(const [0]));
      // Right subtree differs.
      expect(t1.nodeAt(const [1]), isNot(equals(t2.nodeAt(const [1]))));
      // Inside the right subtree: leaf 3 is identical, leaf 2 differs.
      expect(t1.nodeAt(const [1, 1]), t2.nodeAt(const [1, 1]));
      expect(t1.nodeAt(const [1, 0]), isNot(equals(t2.nodeAt(const [1, 0]))));
    });

    test('MerkleLeaf equality and hashCode are value-based', () {
      const a = MerkleLeaf(rowId: 'P1', leafHash: 'aa');
      const b = MerkleLeaf(rowId: 'P1', leafHash: 'aa');
      const c = MerkleLeaf(rowId: 'P1', leafHash: 'bb');
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });
  });
}
