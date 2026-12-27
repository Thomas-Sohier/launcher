// Contract for listing and switching audio output routes (speakers, headset,
// HDMI, Bluetooth). Nothing above this layer knows about PipeWire or wpctl.

import 'package:flutter/foundation.dart';

/// What the sound comes out of.
enum AudioRouteKind { speakers, headphones, display, bluetooth, usb, other }

/// One available audio output sink.
@immutable
class AudioRoute {
  const AudioRoute({
    required this.id,
    required this.name,
    required this.isDefault,
    this.kind = AudioRouteKind.other,
  });

  final String id;

  /// Name of the device: what tells it from another one of its [kind]. Empty
  /// when the kind says it all (the built-in speakers).
  final String name;
  final bool isDefault;
  final AudioRouteKind kind;

  AudioRoute copyWith({bool? isDefault}) => AudioRoute(
    id: id,
    name: name,
    isDefault: isDefault ?? this.isDefault,
    kind: kind,
  );

  @override
  bool operator ==(Object other) =>
      other is AudioRoute &&
      other.id == id &&
      other.name == name &&
      other.isDefault == isDefault &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, name, isDefault, kind);

  @override
  String toString() =>
      'AudioRoute($id: ${kind.name} $name${isDefault ? ' *' : ''})';
}

/// Failure when reading or switching the audio output route.
class AudioRouteException implements Exception {
  const AudioRouteException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class AudioRoutePort {
  /// Returns available audio output routes, empty when unsupported or
  /// unavailable.
  Future<List<AudioRoute>> listRoutes();

  /// Sets the active default output route by [id].
  /// Throws [AudioRouteException] on failure.
  Future<void> setDefault(String id);
}

/// Inert backend for platforms without an audio route switcher.
class UnsupportedAudioRoute implements AudioRoutePort {
  const UnsupportedAudioRoute();

  @override
  Future<List<AudioRoute>> listRoutes() async => const [];

  @override
  Future<void> setDefault(String id) async =>
      throw const AudioRouteException('Audio output switching is unavailable');
}
