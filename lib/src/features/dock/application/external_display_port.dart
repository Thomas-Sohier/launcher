// Contract: detect whether an external display (HDMI, DisplayPort) is
// currently connected, used by Smart Dock Mode.

abstract interface class ExternalDisplayPort {
  /// Whether at least one external display is connected: the current state
  /// when listened to, then each change. Cancelling stops following it.
  Stream<bool> watchExternalConnected();
}

/// Inert backend for platforms without external display detection.
final class UnsupportedExternalDisplay implements ExternalDisplayPort {
  const UnsupportedExternalDisplay();

  @override
  Stream<bool> watchExternalConnected() => Stream.value(false);
}
