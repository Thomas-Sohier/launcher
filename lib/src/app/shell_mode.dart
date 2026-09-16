/// Route-level mode. An active session may be retained while [home] or
/// [settings] is visible; its lifecycle state lives in AppController.
enum ShellMode { home, settings, controllers }

extension ShellModeContext on ShellMode {
  bool get isLauncherSurface => this == ShellMode.home;
  bool get isSettingsSurface => this == ShellMode.settings;
}
