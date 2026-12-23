/// Route-level mode. An active session may be retained while [home],
/// [settings] or [gameConfig] is visible; its lifecycle state lives in
/// AppController.
enum ShellMode { home, settings, controllers, gameConfig }

extension ShellModeContext on ShellMode {
  bool get isLauncherSurface => this == ShellMode.home;
  bool get isSettingsSurface =>
      this == ShellMode.settings || this == ShellMode.gameConfig;
}
