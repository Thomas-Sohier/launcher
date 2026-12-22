/// A file of the launcher that could not be read or written: what the
/// stores and the configuration throw instead of a `dart:io` error. Its text
/// can be shown as is.
class StoreException implements Exception {
  const StoreException(this.message);

  final String message;

  @override
  String toString() => message;
}
