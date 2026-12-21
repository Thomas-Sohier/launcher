// Réglages rapides Linux : steamos-manager (profil, TDP), logind
// (luminosité), wpctl (volume). Les accès D-Bus et disque sont injectés ;
// la traduction vers le contrat est pure.

import 'dart:io';

import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';

typedef QuickProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

/// steamos-manager (bus session), sans type D-Bus.
abstract interface class SteamOsManagerSource {
  Future<List<String>> availableProfiles();
  Future<String?> profile();
  Future<void> setProfile(String id);

  /// Null si l'interface TDP n'est pas exposée.
  Future<({int min, int max, int current})?> tdp();
  Future<void> setTdp(int watts);
}

/// logind `Session.SetBrightness` (bus système).
abstract interface class LogindBrightnessSink {
  Future<void> set(String subsystem, String device, int value);
}

/// Un rétroéclairage `/sys/class/backlight/<name>`.
class Backlight {
  const Backlight(this.name, this.current, this.max);
  final String name;
  final int current;
  final int max;
}

abstract interface class BacklightReader {
  Future<Backlight?> read();
}

class SysfsBacklightReader implements BacklightReader {
  SysfsBacklightReader({this.root = '/sys/class/backlight'});
  final String root;

  @override
  Future<Backlight?> read() async {
    try {
      final dir = Directory(root);
      if (!await dir.exists()) return null;
      await for (final entry in dir.list()) {
        final name = entry.path.split(RegExp(r'[\\/]')).last;
        final max = int.tryParse(
          (await File('${entry.path}/max_brightness').readAsString()).trim(),
        );
        final cur = int.tryParse(
          (await File('${entry.path}/brightness').readAsString()).trim(),
        );
        if (max != null && max > 0 && cur != null) {
          return Backlight(name, cur, max);
        }
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }
}

class LinuxQuickSettings implements QuickSettingsPort {
  LinuxQuickSettings({
    this.steamos,
    this.logind,
    BacklightReader? backlight,
    QuickProcessRunner? runner,
  }) : _backlight = backlight ?? SysfsBacklightReader(),
       _run = runner ?? Process.run;

  final SteamOsManagerSource? steamos;
  final LogindBrightnessSink? logind;
  final BacklightReader _backlight;
  final QuickProcessRunner _run;

  /// argv fixes de `wpctl` (aucune valeur d'utilisateur concaténée).
  static const sink = '@DEFAULT_AUDIO_SINK@';
  static List<String> volumeGetArgv() => ['wpctl', 'get-volume', sink];
  static List<String> volumeSetArgv(double v) => [
    'wpctl',
    'set-volume',
    sink,
    v.clamp(0.0, 1.0).toStringAsFixed(2),
  ];

  @override
  Future<QuickSettings> read() async {
    double? volume;
    try {
      final r = await _run('wpctl', volumeGetArgv().sublist(1));
      if (r.exitCode == 0) volume = parseWpctlVolume('${r.stdout}');
    } on Object {
      volume = null;
    }

    double? brightness;
    try {
      final b = await _backlight.read();
      if (b != null) brightness = b.current / b.max;
    } on Object {
      brightness = null;
    }

    var profiles = const <String>[];
    String? profile;
    ({int min, int max, int current})? tdp;
    final manager = steamos;
    if (manager != null) {
      try {
        profiles = await manager.availableProfiles();
        profile = await manager.profile();
      } on Object {
        profiles = const [];
        profile = null;
      }
      try {
        tdp = await manager.tdp();
      } on Object {
        tdp = null;
      }
    }
    return QuickSettings(
      brightness: brightness,
      volume: volume,
      profiles: profiles,
      profile: profile,
      tdp: tdp == null
          ? null
          : TdpRange(min: tdp.min, max: tdp.max, current: tdp.current),
    );
  }

  @override
  Future<void> setBrightness(double value) async {
    final sink = logind;
    if (sink == null) {
      throw const QuickSettingsException(
        QuickSetting.brightness,
        'Brightness control is not available',
      );
    }
    final Backlight? b;
    try {
      b = await _backlight.read();
    } on Object catch (e) {
      throw QuickSettingsException(QuickSetting.brightness, '$e');
    }
    if (b == null) {
      throw const QuickSettingsException(
        QuickSetting.brightness,
        'No backlight found',
      );
    }
    // Jamais complètement éteint : 1 est le plancher.
    final raw = (value.clamp(0.0, 1.0) * b.max).round().clamp(1, b.max);
    try {
      await sink.set('backlight', b.name, raw);
    } on Object catch (e) {
      throw QuickSettingsException(QuickSetting.brightness, '$e');
    }
  }

  @override
  Future<void> setVolume(double value) async {
    final argv = volumeSetArgv(value);
    final ProcessResult r;
    try {
      r = await _run(argv.first, argv.sublist(1));
    } on ProcessException catch (e) {
      throw QuickSettingsException(QuickSetting.volume, e.message);
    }
    if (r.exitCode != 0) {
      final reason = '${r.stderr}'.trim();
      throw QuickSettingsException(
        QuickSetting.volume,
        reason.isEmpty ? 'exit code ${r.exitCode}' : reason,
      );
    }
  }

  @override
  Future<void> setPerformanceProfile(String id) =>
      _manager(QuickSetting.performanceProfile, (m) => m.setProfile(id));

  @override
  Future<void> setTdp(int watts) =>
      _manager(QuickSetting.tdp, (m) => m.setTdp(watts));

  Future<void> _manager(
    QuickSetting setting,
    Future<void> Function(SteamOsManagerSource) call,
  ) async {
    final manager = steamos;
    if (manager == null) {
      throw QuickSettingsException(setting, 'steamos-manager is not available');
    }
    try {
      await call(manager);
    } on Object catch (e) {
      throw QuickSettingsException(setting, '$e');
    }
  }
}

/// `Volume: 0.45` ou `Volume: 0.45 [MUTED]` → 0.45 ; null si illisible.
double? parseWpctlVolume(String out) {
  final m = RegExp(r'Volume:\s*([0-9]+(?:\.[0-9]+)?)').firstMatch(out);
  final v = m == null ? null : double.tryParse(m.group(1)!);
  return v?.clamp(0.0, 1.0);
}
