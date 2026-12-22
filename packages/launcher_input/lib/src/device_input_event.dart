import 'package:launcher_input/src/input_event.dart';

/// Événement brut associé au périphérique qui l'a produit.
///
/// Les valeurs restent dans le contrat evdev afin que les diagnostics soient
/// identiques sur Linux et dans les adaptateurs de test.
class DeviceInputEvent {
  DeviceInputEvent({
    required this.eventPath,
    required this.event,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  final String eventPath;
  final InputEvent event;
  final DateTime timestamp;
}
