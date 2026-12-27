// Contract for the backlight saving of the built-in panel: the panel dims its
// backlight and brightens the picture to make up for it. Platform selection
// happens once in `providers/panel_saving_providers.dart`.

/// The panel refused the change; the detail is in the journal. [message] is an
/// AppStrings key.
class PanelSavingException implements Exception {
  const PanelSavingException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class PanelSavingPort {
  /// Strongest level.
  static const maxLevel = 4;

  /// The built-in panel has this setting and the launcher may change it.
  Future<bool> isSupported();

  /// From 0 (off, true colours) to [maxLevel]; brought back within these
  /// bounds. Throws [PanelSavingException].
  Future<void> setLevel(int level);
}

class UnsupportedPanelSaving implements PanelSavingPort {
  const UnsupportedPanelSaving();

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> setLevel(int level) async =>
      throw const PanelSavingException('Not available on this machine');
}
