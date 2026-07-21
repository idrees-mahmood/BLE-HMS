import 'package:drift/drift.dart';

@DataClassName('StaffProfile')
class StaffProfiles extends Table {
  TextColumn get staffId => text()();
  TextColumn get name => text()();
  TextColumn get role => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {staffId};
}