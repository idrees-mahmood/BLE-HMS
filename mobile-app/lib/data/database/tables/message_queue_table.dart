import 'package:drift/drift.dart';

@DataClassName('QueuedMessage')
class MessageQueue extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get messageId => text().unique()();
  TextColumn get messageType => text()();
  TextColumn get payload => text()();
  TextColumn get targetDeviceId => text().nullable()();
  IntColumn get priority => integer().withDefault(const Constant(5))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get nextRetryAt => dateTime()();
  BoolColumn get sent => boolean().withDefault(const Constant(false))();
}