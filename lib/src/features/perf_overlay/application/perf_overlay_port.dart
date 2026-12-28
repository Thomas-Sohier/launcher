// Contrat de l'overlay de performance (mangoapp). Intentions seulement.
// Implémentation Linux : `linux_perf_overlay.dart`, choix unique dans
// `providers/perf_providers.dart`.

enum PerfOverlayLevel { off, fps, compact, detail }

class PerfOverlayException implements Exception {
  const PerfOverlayException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class PerfOverlayPort {
  /// Faux quand la session ne pilote aucun overlay : la ligne est grisée.
  bool get isAvailable;

  /// Null si illisible.
  Future<PerfOverlayLevel?> read();
  Future<void> set(PerfOverlayLevel level);
}

class UnsupportedPerfOverlay implements PerfOverlayPort {
  const UnsupportedPerfOverlay();

  static const reason = 'Performance overlay is not available on this platform';

  @override
  bool get isAvailable => false;
  @override
  Future<PerfOverlayLevel?> read() async => null;
  @override
  Future<void> set(PerfOverlayLevel level) async =>
      throw const PerfOverlayException(reason);
}
