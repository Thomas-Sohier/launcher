import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';

class SettingsView {
  const SettingsView({
    required this.guideBinding,
    required this.gamepadCount,
    this.moonlightHost = 'Not configured',
    this.moonlightProfile = '1080p · 60 FPS',
    this.moonlightApplication = 'Desktop',
    this.streamProfile,
    this.detectedGames = '',
    this.windowsGames = 'Disabled',
  });

  final Binding guideBinding;
  final int gamepadCount;
  final String moonlightHost;
  final String moonlightProfile;
  final String moonlightApplication;
  final MoonlightProfile? streamProfile;

  /// Outcome of the last game-folder scan, already worded for display.
  final String detectedGames;

  /// What runs Windows executables (`Native`, `wine`, `Disabled`),
  /// untranslated.
  final String windowsGames;
}
