import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';

/// What the Settings page is laid out from: which rows and applications exist.
/// The readings of [SettingsView] are left to the rows that show them.
@immutable
class SettingsStructure {
  const SettingsStructure({
    this.applications = const [],
    this.screenBlanking = false,
    this.chargeLimit = false,
    this.hasBattery = false,
    this.canLearnGuide = true,
    this.ledControl = false,
    this.rumbleControl = false,
    this.missingEnhancements = const {},
  });

  final List<MenuEntry> applications;
  final bool screenBlanking;

  /// The battery's charge can be limited here.
  final bool chargeLimit;

  /// The machine reports a battery.
  final bool hasBattery;

  /// The input backend supports learning a Guide button binding.
  final bool canLearnGuide;

  /// Joystick ring LEDs can be controlled on this machine.
  final bool ledControl;

  /// Controller rumble intensity can be controlled on this machine.
  final bool rumbleControl;
  final EnhancementGaps missingEnhancements;

  @override
  bool operator ==(Object other) =>
      other is SettingsStructure &&
      listEquals(applications, other.applications) &&
      screenBlanking == other.screenBlanking &&
      chargeLimit == other.chargeLimit &&
      hasBattery == other.hasBattery &&
      canLearnGuide == other.canLearnGuide &&
      ledControl == other.ledControl &&
      rumbleControl == other.rumbleControl &&
      mapEquals(missingEnhancements, other.missingEnhancements);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(applications),
    screenBlanking,
    chargeLimit,
    hasBattery,
    canLearnGuide,
    ledControl,
    rumbleControl,
    Object.hashAllUnordered(missingEnhancements.keys),
  );
}

@immutable
class SettingsView {
  const SettingsView({
    required this.guideBinding,
    required this.gamepadCount,
    this.detectedGames = '',
    this.windowsGames = 'Disabled',
    this.applications = const [],
    this.system = const SystemInfo(),
    this.address,
    this.screenSize,
    this.screenBlanking = false,
    this.chargeLimit = ChargeLimit.unsupported,
    this.hasBattery = false,
    this.canLearnGuide = true,
    this.ledControl = false,
    this.rumbleControl = false,
    this.missingEnhancements = const {},
  });

  final Binding guideBinding;
  final int gamepadCount;

  /// Outcome of the last game-folder scan, already worded for display.
  final String detectedGames;

  /// What runs Windows executables (`Native`, `wine`, `Disabled`),
  /// untranslated.
  final String windowsGames;

  /// The applications added by hand, in config order.
  final List<MenuEntry> applications;

  /// What the About page reports about the machine; empty fields are null.
  final SystemInfo system;

  /// IPv4 address of this machine, shown by the About page.
  final String? address;

  /// Display size in physical pixels. Only the screen knows it, so the page
  /// hands it in ([withScreenSize]) instead of the port guessing.
  final Size? screenSize;

  /// The launcher switches the idle screen off itself here.
  final bool screenBlanking;

  final ChargeLimit chargeLimit;

  /// The machine reports a battery.
  final bool hasBattery;

  /// The input backend supports learning a Guide button binding.
  final bool canLearnGuide;

  /// Joystick ring LEDs can be controlled on this machine.
  final bool ledControl;

  /// Controller rumble intensity can be controlled on this machine.
  final bool rumbleControl;

  /// What this machine lacks of the graphics enhancements.
  final EnhancementGaps missingEnhancements;

  SettingsStructure get structure => SettingsStructure(
    applications: applications,
    screenBlanking: screenBlanking,
    chargeLimit: chargeLimit.isSupported,
    hasBattery: hasBattery,
    canLearnGuide: canLearnGuide,
    ledControl: ledControl,
    rumbleControl: rumbleControl,
    missingEnhancements: missingEnhancements,
  );

  @override
  bool operator ==(Object other) =>
      other is SettingsView &&
      guideBinding == other.guideBinding &&
      gamepadCount == other.gamepadCount &&
      detectedGames == other.detectedGames &&
      windowsGames == other.windowsGames &&
      listEquals(applications, other.applications) &&
      system == other.system &&
      address == other.address &&
      screenSize == other.screenSize &&
      screenBlanking == other.screenBlanking &&
      chargeLimit == other.chargeLimit &&
      hasBattery == other.hasBattery &&
      canLearnGuide == other.canLearnGuide &&
      ledControl == other.ledControl &&
      rumbleControl == other.rumbleControl &&
      mapEquals(missingEnhancements, other.missingEnhancements);

  @override
  int get hashCode => Object.hash(
    guideBinding,
    gamepadCount,
    detectedGames,
    windowsGames,
    Object.hashAll(applications),
    system,
    address,
    screenSize,
    screenBlanking,
    chargeLimit,
    hasBattery,
    canLearnGuide,
    ledControl,
    rumbleControl,
    Object.hashAllUnordered(missingEnhancements.keys),
  );

  /// Same view, told the screen it is drawn on.
  SettingsView withScreenSize(Size? size) => SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
    detectedGames: detectedGames,
    windowsGames: windowsGames,
    applications: applications,
    system: system,
    address: address,
    screenSize: size,
    screenBlanking: screenBlanking,
    chargeLimit: chargeLimit,
    hasBattery: hasBattery,
    canLearnGuide: canLearnGuide,
    ledControl: ledControl,
    rumbleControl: rumbleControl,
    missingEnhancements: missingEnhancements,
  );
}
