import 'package:meta/meta.dart';

/// Nœud d'entrée identifié avec nom constructeur et classification matérielle.
@immutable
class InputDeviceInfo {
  const InputDeviceInfo({
    required this.eventPath,
    required this.name,
    required this.isGamepad,
  });

  /// Chemin absolu vers le descripteur Linux `/dev/input/eventN`.
  final String eventPath;

  /// Nom convivial du matériel (extrait de /sys ou by-id).
  final String name;

  /// Vrai si le périphérique a été formellement classifié comme manette/joystick.
  final bool isGamepad;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InputDeviceInfo &&
          runtimeType == other.runtimeType &&
          eventPath == other.eventPath &&
          name == other.name &&
          isGamepad == other.isGamepad;

  @override
  int get hashCode => Object.hash(eventPath, name, isGamepad);

  @override
  String toString() =>
      'InputDeviceInfo($name -> $eventPath, gamepad:$isGamepad)';
}
