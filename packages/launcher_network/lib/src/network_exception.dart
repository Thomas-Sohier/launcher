/// A Wi-Fi or WireGuard action that failed. [message] is a fixed English
/// sentence, translated by `AppStrings.text`; the technical detail is logged.
class NetworkException implements Exception {
  const NetworkException(this.message);

  final String message;

  @override
  String toString() => message;
}
