import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';

/// What this machine can do: which Settings rows exist on it.
@immutable
class MachineCapabilities {
  const MachineCapabilities({
    this.screenBlanking = false,
    this.chargeLimit = false,
    this.hasBattery = false,
    this.canLearnGuide = true,
    this.ledControl = false,
    this.rumbleControl = false,
    this.missingEnhancements = const {},
  });

  /// The launcher switches the idle screen off itself here.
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

  /// What this machine lacks of the graphics enhancements.
  final EnhancementGaps missingEnhancements;

  @override
  bool operator ==(Object other) =>
      other is MachineCapabilities &&
      screenBlanking == other.screenBlanking &&
      chargeLimit == other.chargeLimit &&
      hasBattery == other.hasBattery &&
      canLearnGuide == other.canLearnGuide &&
      ledControl == other.ledControl &&
      rumbleControl == other.rumbleControl &&
      mapEquals(missingEnhancements, other.missingEnhancements);

  @override
  int get hashCode => Object.hash(
    screenBlanking,
    chargeLimit,
    hasBattery,
    canLearnGuide,
    ledControl,
    rumbleControl,
    Object.hashAllUnordered(missingEnhancements.keys),
  );
}
