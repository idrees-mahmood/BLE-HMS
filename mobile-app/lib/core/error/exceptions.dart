class DatabaseException implements Exception {
  final String message;

  const DatabaseException(this.message);

  @override
  String toString() => 'DatabaseException: $message';
}

class BleException implements Exception {
  final String message;

  const BleException(this.message);

  @override
  String toString() => 'BleException: $message';
}

class SyncException implements Exception {
  final String message;

  const SyncException(this.message);

  @override
  String toString() => 'SyncException: $message';
}

class ValidationException implements Exception {
  final String message;

  const ValidationException(this.message);

  @override
  String toString() => 'ValidationException: $message';
}