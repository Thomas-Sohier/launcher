import 'package:launcher_input/launcher_input.dart';

class SettingsView {
  const SettingsView({
    required this.guideBinding,
    required this.gamepadCount,
    this.moonlightHost = 'Not configured',
    this.moonlightProfile = '1080p · 60 FPS',
    this.moonlightApplication = 'Desktop',
  });

  final Binding guideBinding;
  final int gamepadCount;
  final String moonlightHost;
  final String moonlightProfile;
  final String moonlightApplication;
}
