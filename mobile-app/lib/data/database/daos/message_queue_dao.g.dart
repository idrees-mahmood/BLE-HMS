// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'message_queue_dao.dart';

// ignore_for_file: type=lint
mixin _$MessageQueueDaoMixin on DatabaseAccessor<AppDatabase> {
  $MessageQueueTable get messageQueue => attachedDatabase.messageQueue;
  MessageQueueDaoManager get managers => MessageQueueDaoManager(this);
}

class MessageQueueDaoManager {
  final _$MessageQueueDaoMixin _db;
  MessageQueueDaoManager(this._db);
  $$MessageQueueTableTableManager get messageQueue =>
      $$MessageQueueTableTableManager(_db.attachedDatabase, _db.messageQueue);
}
