/// A file of the launcher's own state that could not be written: what the
/// stores throw instead of a `dart:io` error.
class StoreException implements Exception {
  const StoreException(this.message);

  final String message;

  @override
  String toString() => 'StoreException: $message';
}
