import 'package:meta/meta.dart';

/// État de disponibilité d'un périphérique d'entrée.
enum InputDeviceStatus { connected, disconnected, unavailable }

/// Nœud d'entrée identifié avec nom constructeur et classification matérielle.
@immutable
class InputDeviceInfo {
  const InputDeviceInfo({
    required this.eventPath,
    required this.name,
    required this.isGamepad,
    this.status = InputDeviceStatus.connected,
    this.lastActivity,
    this.error,
  });

  /// Chemin absolu vers le descripteur Linux `/dev/input/eventN`.
  final String eventPath;

  /// Nom convivial du matériel (extrait de /sys ou by-id).
  final String name;

  /// Vrai si le périphérique a été formellement classifié comme manette/joystick.
  final bool isGamepad;

  /// Disponibilité de la manette au dernier scan.
  final InputDeviceStatus status;

  /// Dernier événement reçu de ce périphérique, quand il est connu.
  final DateTime? lastActivity;

  /// Diagnostic associé à un périphérique non disponible.
  final String? error;

  bool get isConnected => status == InputDeviceStatus.connected;

  InputDeviceInfo copyWith({
    String? eventPath,
    String? name,
    bool? isGamepad,
    InputDeviceStatus? status,
    DateTime? lastActivity,
    String? error,
  }) {
    return InputDeviceInfo(
      eventPath: eventPath ?? this.eventPath,
      name: name ?? this.name,
      isGamepad: isGamepad ?? this.isGamepad,
      status: status ?? this.status,
      lastActivity: lastActivity ?? this.lastActivity,
      error: error ?? this.error,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InputDeviceInfo &&
          runtimeType == other.runtimeType &&
          eventPath == other.eventPath &&
          name == other.name &&
          isGamepad == other.isGamepad &&
          status == other.status &&
          lastActivity == other.lastActivity &&
          error == other.error;

  @override
  int get hashCode =>
      Object.hash(eventPath, name, isGamepad, status, lastActivity, error);

  @override
  String toString() =>
      'InputDeviceInfo($name -> $eventPath, gamepad:$isGamepad, status:${status.name})';
}
