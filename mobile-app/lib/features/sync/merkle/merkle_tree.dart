import 'package:crypto/crypto.dart';

/// A single leaf in a per-table Merkle tree.
///
/// Holds the row's primary key (so the initiator can issue a `row_request`
/// when the walk lands on a divergent leaf) plus the cached leaf hash
/// produced by [leafHash] at write time and stored in the table's
/// `row_leaf_hash` column. The leaf hash is a 32-character hex string
/// (128 bits, per Phase A's `_trunc128`).
class MerkleLeaf {
  final String rowId;
  final String leafHash; // 32 hex chars (128 bits)
  const MerkleLeaf({required this.rowId, required this.leafHash});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MerkleLeaf &&
          other.rowId == rowId &&
          other.leafHash == leafHash);

  @override
  int get hashCode => Object.hash(rowId, leafHash);

  @override
  String toString() => 'MerkleLeaf(rowId: $rowId, leafHash: $leafHash)';
}

/// In-memory binary Merkle tree over the leaves of a per-table digest.
///
/// Properties:
/// - Leaves are pre-sorted by primary key by the caller. The order is
///   load-bearing — two phones with the same logical state must produce
///   identical trees byte-for-byte.
/// - Internal nodes are `sha128(leftHashBytes || rightHashBytes)` over the
///   raw 16-byte node hashes (not over the hex strings).
/// - For odd-width levels, the right-most node is **promoted unchanged**
///   to the next level (rather than paired with an empty sibling). This
///   keeps the tree dense, makes `nodeAt([…, 1])` past the right edge
///   return the empty-string sentinel `''` (so the walk protocol can
///   detect asymmetric subtrees).
/// - Tree height is the number of levels (1 for a single-leaf tree). An
///   empty tree has height 0 and root `''`.
/// - The root is exposed as both [root] and [rootHash] — same value, two
///   names because the wire protocol says "root hash" while the Dart API
///   historically used "root". Both spellings stay alive to avoid forcing
///   a churn in either reader.
class MerkleTree {
  /// PK-sorted leaves, exactly as supplied to [MerkleTree.fromLeaves].
  final List<MerkleLeaf> leaves;

  /// Level 0 is the leaves (hashes only, as hex strings). Level
  /// `_levels.length - 1` is a singleton `[root]`. An empty tree has
  /// `_levels == []`.
  final List<List<String>> _levels;

  /// Number of levels in the tree. `0` for an empty tree, `1` for a
  /// single-leaf tree, `ceil(log2(N))+1` otherwise. Note: height counts
  /// the leaves as a level, so a 2-leaf tree has height 2 internally,
  /// but the public API reports it as the depth of the longest
  /// path from root *to* a leaf — see the [height] getter.
  final int _levelCount;

  MerkleTree._(this.leaves, this._levels, this._levelCount);

  /// Root hash of the tree. Empty string for an empty tree.
  String get root => _levels.isEmpty ? '' : _levels.last.first;

  /// Alias for [root] matching the wire-protocol vocabulary.
  String get rootHash => root;

  /// Depth of the tree counted as root-to-leaf edges. An empty tree is
  /// height 0; a single-leaf tree is height 1; an N-leaf tree is
  /// `ceil(log2(N))` for N>=2, but we report `_levelCount - 1` so the
  /// walk protocol can use `path.length >= height` as the leaf-termination
  /// predicate. A single-leaf tree is defined to have height 1.
  int get height {
    if (_levelCount == 0) return 0;
    if (_levelCount == 1) return 1; // single leaf — treated as height 1
    return _levelCount - 1;
  }

  /// Total number of leaves in the tree.
  int get leafCount => leaves.length;

  /// Hash at the binary path. `[]` returns root; each subsequent
  /// element (0=left, 1=right) walks one level down. Returns `''` if
  /// the path descends into an empty subtree (right side of an
  /// odd-width level — see the class-level doc for the odd-leaf
  /// convention) or runs off the end of the tree past a leaf.
  String nodeAt(List<int> path) {
    if (_levels.isEmpty) return '';
    int level = _levels.length - 1; // start at root level
    int idx = 0;
    for (final bit in path) {
      if (level == 0) {
        // Already at a leaf — descending further is undefined. Treat it
        // as the leaf hash itself: the walk
        // is asking about a path beyond the tree's terminal depth.
        return _levels[0][idx];
      }
      idx = idx * 2 + bit;
      level -= 1;
      if (idx >= _levels[level].length) return ''; // empty subtree
    }
    return _levels[level][idx];
  }

  /// Returns the [MerkleLeaf] at index [index] in PK-sorted order, or
  /// `null` if the index is out of range.
  MerkleLeaf? leafAt(int index) {
    if (index < 0 || index >= leaves.length) return null;
    return leaves[index];
  }

  /// Build a tree from PK-sorted leaves. The caller is responsible for
  /// the sort — passing unsorted input is a silent bug because the
  /// hash chain over a different ordering would still be valid, just
  /// not byte-equal to a peer's tree.
  factory MerkleTree.fromLeaves(List<MerkleLeaf> leaves) {
    if (leaves.isEmpty) {
      return MerkleTree._(const [], const [], 0);
    }
    final levels = <List<String>>[
      [for (final l in leaves) l.leafHash],
    ];
    while (levels.last.length > 1) {
      final prev = levels.last;
      final next = <String>[];
      for (var i = 0; i < prev.length; i += 2) {
        if (i + 1 < prev.length) {
          next.add(_internal(prev[i], prev[i + 1]));
        } else {
          // Odd width — promote the rightmost node unchanged.
          // Choice rationale: vs. pairing with the empty hash, this
          // keeps each level's width equal to ceil(prev.length/2)
          // without introducing a magic "empty" hash that would
          // collide with a future sentinel. The walk detects the
          // asymmetry because the peer's tree, if it had the missing
          // sibling, would have produced a different internal hash
          // one level up.
          next.add(prev[i]);
        }
      }
      levels.add(next);
    }
    return MerkleTree._(
        List<MerkleLeaf>.unmodifiable(leaves), levels, levels.length);
  }

  /// `sha128(leftBytes || rightBytes)` — internal node hash. The
  /// hex-decode here is the bottleneck for very wide trees; if profiling
  /// ever flags it, switch to `Uint8List` leaves throughout. For the
  /// 2000-row tables in the evaluation run this is cheap
  /// enough not to matter.
  ///
  /// Uses SHA-256 truncated to 128 bits — mirrors Phase A's `_trunc128`
  /// in `row_digest.dart` (kept inline rather than reused because that
  /// helper is private to the digest file and the Merkle layer is the
  /// only other site that wants exactly the same width).
  static String _internal(String leftHex, String rightHex) {
    final bytes = <int>[
      ..._hexToBytes(leftHex),
      ..._hexToBytes(rightHex),
    ];
    final full = sha256.convert(bytes).toString();
    return full.substring(0, 32);
  }

  static List<int> _hexToBytes(String h) {
    final out = <int>[];
    for (var i = 0; i < h.length; i += 2) {
      out.add(int.parse(h.substring(i, i + 2), radix: 16));
    }
    return out;
  }
}
