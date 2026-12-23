/// steamos-manager (bus session), sans type D-Bus.
abstract interface class SteamOsManagerSource {
  Future<List<String>> availableProfiles();
  Future<String?> profile();
  Future<void> setProfile(String id);

  /// Null si l'interface TDP n'est pas exposée.
  Future<({int min, int max, int current})?> tdp();
  Future<void> setTdp(int watts);

  /// Null si l'interface GPU n'est pas exposée.
  Future<GpuClockInfo?> gpuClock();

  /// Passe le niveau GPU en `manual` puis fixe la fréquence (MHz).
  Future<void> setGpuClock(int mhz);

  /// Rend la main au pilote (niveau `auto`).
  Future<void> resetGpuClock();

  /// Null si l'interface `CpuBoost1` n'est pas exposée.
  Future<bool?> cpuBoost();
  Future<void> setCpuBoost({required bool enabled});

  Future<void> close();
}

/// Fréquence GPU manuelle : bornes et valeur en MHz, [manual] = niveau
/// `manual` actif.
class GpuClockInfo {
  const GpuClockInfo({
    required this.min,
    required this.max,
    required this.current,
    required this.manual,
  });
  final int min;
  final int max;
  final int current;
  final bool manual;
}
