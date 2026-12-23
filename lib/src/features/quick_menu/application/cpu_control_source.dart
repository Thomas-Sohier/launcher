/// Contrôle matériel CPU (PowerStation), sans type D-Bus.
abstract interface class CpuControlSource {
  /// Null si l'interface CPU ou la propriété n'est pas exposée.
  Future<bool?> boostEnabled();
  Future<void> setBoostEnabled({required bool enabled});

  /// Null si la propriété SMT n'est pas exposée.
  Future<bool?> smtEnabled();
  Future<void> setSmtEnabled({required bool enabled});

  /// Nombre total et nombre actif de cœurs logiques ; null si indisponible.
  Future<({int count, int enabled})?> cores();
  Future<void> setCoresEnabled(int count);

  Future<void> close();
}
