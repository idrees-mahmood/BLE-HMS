import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/message_queue_table.dart';

part 'message_queue_dao.g.dart';

@DriftAccessor(tables: [MessageQueue])
class MessageQueueDao extends DatabaseAccessor<AppDatabase> with _$MessageQueueDaoMixin {
  MessageQueueDao(super.db);

  Future<void> enqueue(MessageQueueCompanion companion) => into(messageQueue).insert(companion);

  Future<List<QueuedMessage>> getPendingMessages() =>
      (select(messageQueue)
            ..where((t) =>
                t.sent.equals(false) &
                t.retryCount.isSmallerThanValue(3) &
                t.nextRetryAt.isSmallerOrEqualValue(DateTime.now()))
            ..orderBy([
              (t) => OrderingTerm.desc(t.priority),
              (t) => OrderingTerm.asc(t.createdAt),
            ]))
          .get();

  Future<void> markSent(int id) =>
      (update(messageQueue)..where((t) => t.id.equals(id))).write(const MessageQueueCompanion(sent: Value(true)));

  Future<void> incrementRetry(int id, DateTime nextRetry) async {
    final existing = await (select(messageQueue)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    await (update(messageQueue)..where((t) => t.id.equals(id))).write(
      MessageQueueCompanion(
        retryCount: Value(existing.retryCount + 1),
        nextRetryAt: Value(nextRetry),
      ),
    );
  }

  Future<void> deleteMessage(int id) => (delete(messageQueue)..where((t) => t.id.equals(id))).go();

  Future<void> deleteSentMessages() => (delete(messageQueue)..where((t) => t.sent.equals(true))).go();
}