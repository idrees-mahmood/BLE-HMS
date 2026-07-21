import 'package:drift/drift.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/message_queue_dao.dart';

abstract interface class MessageQueueRepository {
  Future<void> enqueue({
    required String messageType,
    required String payload,
    String? targetDeviceId,
    int priority,
  });

  Future<List<QueuedMessage>> getPendingMessages();

  Future<void> markSent(int id);

  Future<void> incrementRetry(int id);

  Future<void> deleteMessage(int id);

  Future<void> purgeSentMessages();
}

class MessageQueueRepositoryImpl implements MessageQueueRepository {
  final MessageQueueDao _dao;

  const MessageQueueRepositoryImpl(this._dao);

  @override
  Future<void> enqueue({
    required String messageType,
    required String payload,
    String? targetDeviceId,
    int priority = 5,
  }) {
    final now = DateTime.now();
    return _dao.enqueue(
      MessageQueueCompanion.insert(
        messageId: UuidGenerator.generate(),
        messageType: messageType,
        payload: payload,
        targetDeviceId: Value(targetDeviceId),
        priority: Value(priority),
        createdAt: now,
        nextRetryAt: now,
      ),
    );
  }

  @override
  Future<List<QueuedMessage>> getPendingMessages() => _dao.getPendingMessages();

  @override
  Future<void> markSent(int id) => _dao.markSent(id);

  @override
  Future<void> incrementRetry(int id) {
    final nextRetry = DateTime.now().add(const Duration(seconds: 30));
    return _dao.incrementRetry(id, nextRetry);
  }

  @override
  Future<void> deleteMessage(int id) => _dao.deleteMessage(id);

  @override
  Future<void> purgeSentMessages() => _dao.deleteSentMessages();
}