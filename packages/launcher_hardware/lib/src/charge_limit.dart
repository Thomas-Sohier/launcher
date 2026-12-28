/// Whether the machine stops charging its battery before 100 %.
enum ChargeLimit {
  /// No battery, or one whose charge cannot be limited.
  unsupported,
  off,
  on;

  bool get isSupported => this != unsupported;
}
