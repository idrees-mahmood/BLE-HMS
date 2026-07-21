// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'conflict_branches_dao.dart';

// ignore_for_file: type=lint
mixin _$ConflictBranchesDaoMixin on DatabaseAccessor<AppDatabase> {
  $ConflictBranchesTable get conflictBranches =>
      attachedDatabase.conflictBranches;
  ConflictBranchesDaoManager get managers => ConflictBranchesDaoManager(this);
}

class ConflictBranchesDaoManager {
  final _$ConflictBranchesDaoMixin _db;
  ConflictBranchesDaoManager(this._db);
  $$ConflictBranchesTableTableManager get conflictBranches =>
      $$ConflictBranchesTableTableManager(
          _db.attachedDatabase, _db.conflictBranches);
}
