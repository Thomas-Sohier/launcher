import 'package:flutter/widgets.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';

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
    this.system = const SystemInfo(),
    this.address,
    this.screenSize,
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

  /// What the About page reports about the machine; empty fields are null.
  final SystemInfo system;

  /// IPv4 address of this machine, shown by the About page.
  final String? address;

  /// Display size in physical pixels. Only the screen knows it, so the page
  /// hands it in ([withScreenSize]) instead of the port guessing.
  final Size? screenSize;

  /// Same view, told the screen it is drawn on.
  SettingsView withScreenSize(Size? size) => SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
    moonlightHost: moonlightHost,
    moonlightProfile: moonlightProfile,
    moonlightApplication: moonlightApplication,
    streamProfile: streamProfile,
    detectedGames: detectedGames,
    windowsGames: windowsGames,
    system: system,
    address: address,
    screenSize: size,
  );
}
