import 'package:meta/meta.dart';

/// État de disponibilité d'un périphérique d'entrée.
enum InputDeviceStatus { connected, disconnected, unavailable }

/// Origine logique d'un périphérique d'entrée.
enum InputDeviceOrigin {
  /// Manette intégrée à la console (gérée par InputPlumber sur Legion Go).
  builtin,

  /// Périphérique virtuel créé par une couche d'émulation (uinput / uhid).
  virtualTarget,

  /// Périphérique physique externe (USB / Bluetooth).
  external,
}

/// Nœud d'entrée identifié avec nom constructeur et classification matérielle.
@immutable
class InputDeviceInfo {
  const InputDeviceInfo({
    required this.eventPath,
    required this.name,
    required this.isGamepad,
    this.status = InputDeviceStatus.connected,
    this.origin = InputDeviceOrigin.external,
    this.virtualTarget,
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

  /// Origine logique du périphérique (intégrée, cible virtuelle ou externe).
  final InputDeviceOrigin origin;

  /// Type de manette virtuelle exposée (ex. `xb360`, `ds5`), lorsque connu.
  final String? virtualTarget;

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
    InputDeviceOrigin? origin,
    String? virtualTarget,
    DateTime? lastActivity,
    String? error,
  }) {
    return InputDeviceInfo(
      eventPath: eventPath ?? this.eventPath,
      name: name ?? this.name,
      isGamepad: isGamepad ?? this.isGamepad,
      status: status ?? this.status,
      origin: origin ?? this.origin,
      virtualTarget: virtualTarget ?? this.virtualTarget,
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
          origin == other.origin &&
          virtualTarget == other.virtualTarget &&
          lastActivity == other.lastActivity &&
          error == other.error;

  @override
  int get hashCode => Object.hash(
        eventPath,
        name,
        isGamepad,
        status,
        origin,
        virtualTarget,
        lastActivity,
        error,
      );

  @override
  String toString() =>
      'InputDeviceInfo($name -> $eventPath, gamepad:$isGamepad, origin:${origin.name}, status:${status.name}${virtualTarget != null ? ', target:$virtualTarget' : ''})';
}
