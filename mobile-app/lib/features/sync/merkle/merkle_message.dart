/// Wire-envelope value objects for the Phase C Merkle anti-entropy
/// protocol.
///
/// Three message types travel inside the `payload` slot of a
/// [BleMessage]:
///
/// - [MerkleWalkRequest]: initiator asks "what's your hash at this
///   path?"
/// - [MerkleWalkResponse]: responder answers with one of three shapes
///   (internal node, leaf, or empty subtree).
/// - [RowRequest]: after the walk lands on a divergent leaf, ask
///   for the row's full body by primary key.
///
/// These classes only carry the inner payload — the
/// `messageType`/`messageId`/`senderDeviceId`/`ttl` envelope still
/// lives on [BleMessage] and is added by [MessageHandler]. Kept
/// deliberately tiny + JSON-only so the protocol contract is one
/// short file rather than spread across the codec layer.
library;

/// Initiator's "do these subtrees agree?" probe. The walk descends
/// from `path=[]` (root) towards leaves; each step appends either
/// 0 (left child) or 1 (right child). The `expectedNodeHash` is the
/// hash *the initiator* sees at `path` in its own tree; the responder
/// compares it against its own and answers with either the same hash
/// (subtree converged), an internal pair (to recurse into), or a
/// leaf (terminal).
class MerkleWalkRequest {
  /// Replicated table name: `patients` / `medical_records` /
  /// `vital_signs`. Stable wire identifier.
  final String table;

  /// Binary path from root. `[]` = root; `[0]` = left child of root;
  /// `[1,0]` = left child of the right child of root; etc.
  final List<int> path;

  /// Hash the initiator sees at `path` in its local Merkle tree.
  /// 32 hex chars (128 bits, matching Phase A's `_trunc128`). Empty
  /// string is legal — it identifies an empty subtree on the
  /// initiator's side and asks the responder whether it agrees.
  final String expectedNodeHash;

  const MerkleWalkRequest({
    required this.table,
    required this.path,
    required this.expectedNodeHash,
  });

  Map<String, dynamic> toJson() => {
        'table': table,
        'path': List<int>.from(path),
        'expected_node_hash': expectedNodeHash,
      };

  factory MerkleWalkRequest.fromJson(Map<String, dynamic> j) =>
      MerkleWalkRequest(
        table: j['table'] as String,
        path: (j['path'] as List).cast<int>(),
        expectedNodeHash: j['expected_node_hash'] as String,
      );

  @override
  String toString() =>
      'MerkleWalkRequest(table: $table, path: $path, expected: $expectedNodeHash)';
}

/// Responder's reply to a [MerkleWalkRequest]. Three shapes — exactly
/// one of `isInternal`, `isLeaf`, `isEmpty` is true.
///
/// - **Internal node** (`isInternal`): the responder's tree has both
///   children at `path`. Initiator recurses into whichever child
///   disagrees with its own.
/// - **Leaf** (`isLeaf`): the responder has terminated at a leaf.
///   `rowId` is the primary key; `leafHash` is the row's cached
///   `row_leaf_hash`. If it equals the initiator's own leaf hash,
///   convergence; otherwise issue a [RowRequest].
/// - **Empty subtree** (`isEmpty`): the responder has no leaves
///   under `path`. Initiator's local subtree, if non-empty, is
///   theirs alone — initiator should push every leaf in it.
class MerkleWalkResponse {
  final String table;
  final List<int> path;

  // Internal-node variant.
  final String? leftHash;
  final String? rightHash;

  /// Number of leaves under [path] in the responder's tree. Only
  /// meaningful for internal nodes (0 otherwise). The initiator uses this
  /// to choose a bulk-subtree transfer over leaf-by-leaf bisection when a
  /// divergent subtree is large (2026-06-03 volume fix). Absent on the
  /// wire from older peers → decodes as 0 → initiator falls back to the
  /// walk.
  final int leafCount;

  // Leaf variant.
  final String? rowId;
  final String? leafHash;

  // Empty-subtree variant: all of the above null.

  const MerkleWalkResponse._({
    required this.table,
    required this.path,
    this.leftHash,
    this.rightHash,
    this.rowId,
    this.leafHash,
    this.leafCount = 0,
  });

  factory MerkleWalkResponse.internal({
    required String table,
    required List<int> path,
    required String leftHash,
    required String rightHash,
    int leafCount = 0,
  }) =>
      MerkleWalkResponse._(
        table: table,
        path: path,
        leftHash: leftHash,
        rightHash: rightHash,
        leafCount: leafCount,
      );

  factory MerkleWalkResponse.leaf({
    required String table,
    required List<int> path,
    required String rowId,
    required String leafHash,
  }) =>
      MerkleWalkResponse._(
        table: table,
        path: path,
        rowId: rowId,
        leafHash: leafHash,
      );

  factory MerkleWalkResponse.empty({
    required String table,
    required List<int> path,
  }) =>
      MerkleWalkResponse._(table: table, path: path);

  bool get isInternal => leftHash != null;
  bool get isLeaf => rowId != null;
  bool get isEmpty => leftHash == null && rowId == null;

  Map<String, dynamic> toJson() {
    if (isInternal) {
      return {
        'table': table,
        'path': List<int>.from(path),
        'left_hash': leftHash,
        'right_hash': rightHash,
        'leaf_count': leafCount,
      };
    }
    if (isLeaf) {
      return {
        'table': table,
        'path': List<int>.from(path),
        'leaf': {'row_id': rowId, 'leaf_hash': leafHash},
      };
    }
    return {
      'table': table,
      'path': List<int>.from(path),
      'leaf': null,
    };
  }

  factory MerkleWalkResponse.fromJson(Map<String, dynamic> j) {
    // Internal nodes carry `left_hash`/`right_hash`. Check first.
    if (j.containsKey('left_hash')) {
      return MerkleWalkResponse.internal(
        table: j['table'] as String,
        path: (j['path'] as List).cast<int>(),
        leftHash: j['left_hash'] as String,
        rightHash: j['right_hash'] as String,
        leafCount: (j['leaf_count'] as int?) ?? 0,
      );
    }
    // Leaf or empty: distinguished by `leaf` being a map vs null.
    final leafField = j['leaf'];
    if (leafField == null) {
      return MerkleWalkResponse.empty(
        table: j['table'] as String,
        path: (j['path'] as List).cast<int>(),
      );
    }
    final leaf = Map<String, dynamic>.from(leafField as Map);
    return MerkleWalkResponse.leaf(
      table: j['table'] as String,
      path: (j['path'] as List).cast<int>(),
      rowId: leaf['row_id'] as String,
      leafHash: leaf['leaf_hash'] as String,
    );
  }

  @override
  String toString() {
    if (isInternal) {
      return 'MerkleWalkResponse.internal(table: $table, path: $path, '
          'left: $leftHash, right: $rightHash)';
    }
    if (isLeaf) {
      return 'MerkleWalkResponse.leaf(table: $table, path: $path, '
          'rowId: $rowId, leafHash: $leafHash)';
    }
    return 'MerkleWalkResponse.empty(table: $table, path: $path)';
  }
}

/// Final step of the walk: the initiator's walk has landed on a
/// divergent leaf, so fetch the responder's full row by primary key.
/// The response is an ordinary `data_update` batch of one row —
/// keeping the row-shipping codec unchanged.
class RowRequest {
  final String table;
  final String rowId;

  const RowRequest({required this.table, required this.rowId});

  Map<String, dynamic> toJson() => {
        'table': table,
        'row_id': rowId,
      };

  factory RowRequest.fromJson(Map<String, dynamic> j) => RowRequest(
        table: j['table'] as String,
        rowId: j['row_id'] as String,
      );

  @override
  String toString() => 'RowRequest(table: $table, rowId: $rowId)';
}

/// Divergence-adaptive bulk pull (2026-06-03). When the walk reaches a
/// divergent subtree that the initiator holds none of, it asks for every
/// row under that subtree at once rather than bisecting to each leaf. The
/// responder enumerates the leaves under [path] and ships their rows as
/// ordinary batched `data_update`s, so the row-shipping codec and the
/// parent-match / dedup gates are all unchanged.
class BulkSubtreeRequest {
  final String table;

  /// Binary path of the subtree root (same encoding as
  /// [MerkleWalkRequest.path]). `[]` means the whole table.
  final List<int> path;

  const BulkSubtreeRequest({required this.table, required this.path});

  Map<String, dynamic> toJson() => {
        'table': table,
        'path': List<int>.from(path),
      };

  factory BulkSubtreeRequest.fromJson(Map<String, dynamic> j) =>
      BulkSubtreeRequest(
        table: j['table'] as String,
        path: (j['path'] as List).cast<int>(),
      );

  @override
  String toString() => 'BulkSubtreeRequest(table: $table, path: $path)';
}
