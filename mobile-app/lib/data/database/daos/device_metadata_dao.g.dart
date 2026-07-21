// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'device_metadata_dao.dart';

// ignore_for_file: type=lint
mixin _$DeviceMetadataDaoMixin on DatabaseAccessor<AppDatabase> {
  $DeviceMetadataTableTable get deviceMetadataTable =>
      attachedDatabase.deviceMetadataTable;
  DeviceMetadataDaoManager get managers => DeviceMetadataDaoManager(this);
}

class DeviceMetadataDaoManager {
  final _$DeviceMetadataDaoMixin _db;
  DeviceMetadataDaoManager(this._db);
  $$DeviceMetadataTableTableTableManager get deviceMetadataTable =>
      $$DeviceMetadataTableTableTableManager(
          _db.attachedDatabase, _db.deviceMetadataTable);
}
