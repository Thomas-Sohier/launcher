import 'package:switch_launcher/src/config/config_value.dart';

/// Navigation sounds (§5.4), synthesised and played through ALSA.
class SoundSettings extends ConfigValue {
  const SoundSettings({
    this.effects = true,
    this.volume = 0.7,
    this.device = 'default',
  });

  /// `sound_effects`.
  final bool effects;

  /// Linear gain of the navigation sounds, from 0 to 1 (`sound_volume`).
  final double volume;

  /// ALSA PCM the sounds are played on (`sound_device`); read once at startup.
  final String device;

  factory SoundSettings.fromMap(Map<String, dynamic> m) => SoundSettings(
    effects: (m['sound_effects'] as bool?) ?? true,
    volume: ((m['sound_volume'] as num?)?.toDouble() ?? 0.7).clamp(0.0, 1.0),
    device: switch (m['sound_device']) {
      final String device when device.trim().isNotEmpty => device.trim(),
      _ => 'default',
    },
  );

  SoundSettings copyWith({bool? effects, double? volume, String? device}) =>
      SoundSettings(
        effects: effects ?? this.effects,
        volume: volume ?? this.volume,
        device: device ?? this.device,
      );

  @override
  List<Object?> get values => [effects, volume, device];
}
