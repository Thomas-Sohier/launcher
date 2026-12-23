// Contract: detect whether an external display (HDMI, DisplayPort) is
// currently connected, used by Smart Dock Mode.

abstract interface class ExternalDisplayPort {
  /// Whether at least one external display connector reports connected.
  Future<bool> isExternalConnected();

  /// Emits distinct connection state changes as external displays are plugged
  /// in or unplugged.
  Stream<bool> watchExternalConnected();

  /// Releases polling timers and stream resources.
  void dispose();
}

/// Inert backend for platforms without external display detection.
final class UnsupportedExternalDisplay implements ExternalDisplayPort {
  const UnsupportedExternalDisplay();

  @override
  Future<bool> isExternalConnected() async => false;

  @override
  Stream<bool> watchExternalConnected() => const Stream.empty();

  @override
  void dispose() {}
}
