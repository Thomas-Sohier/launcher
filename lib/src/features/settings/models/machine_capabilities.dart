import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';

/// What this machine can do: which Settings rows exist on it.
@immutable
class MachineCapabilities {
  const MachineCapabilities({
    this.screenBlanking = false,
    this.chargeLimit = false,
    this.panelSaving = false,
    this.hasBattery = false,
    this.canLearnGuide = true,
    this.ledControl = false,
    this.rumbleControl = false,
    this.hasControllerProfile = false,
    this.hasDesktopMode = false,
    this.hasStorageVolumes = false,
    this.missingEnhancements = const {},
  });

  /// The launcher switches the idle screen off itself here.
  final bool screenBlanking;

  /// The battery's charge can be limited here.
  final bool chargeLimit;

  /// The built-in panel can trade a little colour for less backlight.
  final bool panelSaving;

  /// The machine reports a battery.
  final bool hasBattery;

  /// The input backend supports learning a Guide button binding.
  final bool canLearnGuide;

  /// Joystick ring LEDs can be controlled on this machine.
  final bool ledControl;

  /// Controller rumble intensity can be controlled on this machine.
  final bool rumbleControl;

  /// The input backend supports virtual controller profiles (e.g. InputPlumber).
  final bool hasControllerProfile;

  /// A desktop session can be entered from the launcher on this machine.
  final bool hasDesktopMode;

  /// At least one real storage volume was reported by the storage backend.
  final bool hasStorageVolumes;

  /// What this machine lacks of the graphics enhancements.
  final EnhancementGaps missingEnhancements;

  @override
  bool operator ==(Object other) =>
      other is MachineCapabilities &&
      screenBlanking == other.screenBlanking &&
      chargeLimit == other.chargeLimit &&
      panelSaving == other.panelSaving &&
      hasBattery == other.hasBattery &&
      canLearnGuide == other.canLearnGuide &&
      ledControl == other.ledControl &&
      rumbleControl == other.rumbleControl &&
      hasControllerProfile == other.hasControllerProfile &&
      hasDesktopMode == other.hasDesktopMode &&
      hasStorageVolumes == other.hasStorageVolumes &&
      mapEquals(missingEnhancements, other.missingEnhancements);

  @override
  int get hashCode => Object.hash(
    screenBlanking,
    chargeLimit,
    panelSaving,
    hasBattery,
    canLearnGuide,
    ledControl,
    rumbleControl,
    hasControllerProfile,
    hasDesktopMode,
    hasStorageVolumes,
    Object.hashAllUnordered(missingEnhancements.keys),
  );
}
