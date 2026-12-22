// Réglages rapides Linux : steamos-manager (profil, TDP), logind
// (luminosité), wpctl (volume). Les accès D-Bus et disque sont injectés ;
// la traduction vers le contrat est pure.

import 'dart:io';

import 'package:switch_launcher/src/features/quick_menu/application/backlight.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/steamos_manager_source.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxQuickSettings implements QuickSettingsPort {
  LinuxQuickSettings({
    this.steamos,
    this.logind,
    BacklightReader? backlight,
    CommandRunner? runner,
  }) : _backlight = backlight ?? SysfsBacklightReader(),
       _run = runner ?? Process.run;

  final SteamOsManagerSource? steamos;
  final LogindBrightnessSink? logind;
  final BacklightReader _backlight;
  final CommandRunner _run;

  late final _brightnessWrites = LatestWins<double>(_writeBrightness);
  late final _volumeWrites = LatestWins<double>(_writeVolume);
  late final _tdpWrites = LatestWins<int>(_writeTdp);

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
    final manager = steamos;
    final results = await Future.wait<Object?>([
      _readVolume(),
      _readBrightness(),
      if (manager != null) _readProfiles(manager),
      if (manager != null) _readTdp(manager),
      if (manager != null) _readGpuClock(manager),
    ]);
    final profiles = manager == null
        ? (profiles: const <String>[], profile: null as String?)
        : results[2]! as ({List<String> profiles, String? profile});
    final tdp = manager == null
        ? null
        : results[3] as ({int min, int max, int current})?;
    final gpu = manager == null ? null : results[4] as GpuClockInfo?;
    return QuickSettings(
      brightness: results[1] as double?,
      volume: results[0] as double?,
      profiles: profiles.profiles,
      profile: profiles.profile,
      tdp: _range(tdp),
      gpuClock: gpu == null
          ? null
          : GpuClockRange(
              min: gpu.min,
              max: gpu.max,
              current: gpu.current,
              manual: gpu.manual,
            ),
    );
  }

  Future<GpuClockInfo?> _readGpuClock(SteamOsManagerSource manager) async {
    try {
      return await manager.gpuClock();
    } on Object {
      return null;
    }
  }

  Future<double?> _readVolume() async {
    try {
      return parseWpctlVolume(await _run.checked(volumeGetArgv()));
    } on Object {
      return null;
    }
  }

  @override
  Future<double?> readBrightness() => _readBrightness();

  Future<double?> _readBrightness() async {
    try {
      final b = await _backlight.read();
      return b == null ? null : b.current / b.max;
    } on Object {
      return null;
    }
  }

  Future<({List<String> profiles, String? profile})> _readProfiles(
    SteamOsManagerSource manager,
  ) async {
    try {
      final results = await Future.wait<Object?>([
        manager.availableProfiles(),
        manager.profile(),
      ]);
      return (
        profiles: results[0]! as List<String>,
        profile: results[1] as String?,
      );
    } on Object {
      return (profiles: const <String>[], profile: null);
    }
  }

  @override
  Future<TdpRange?> readTdp() async {
    final manager = steamos;
    if (manager == null) return null;
    return _range(await _readTdp(manager));
  }

  static TdpRange? _range(({int min, int max, int current})? tdp) => tdp == null
      ? null
      : TdpRange(min: tdp.min, max: tdp.max, current: tdp.current);

  Future<({int min, int max, int current})?> _readTdp(
    SteamOsManagerSource manager,
  ) async {
    try {
      return await manager.tdp();
    } on Object {
      return null;
    }
  }

  @override
  Future<void> dispose() => Future.wait([
    if (steamos case final source?) _close('steamos-manager', source.close),
    if (logind case final sink?) _close('logind', sink.close),
  ]);

  Future<void> _close(String name, Future<void> Function() close) async {
    try {
      await close();
    } on Object catch (e) {
      Log.quickMenu.warning('$name: close failed', e);
    }
  }

  @override
  Future<void> setBrightness(double value) => _brightnessWrites(value);

  Future<void> _writeBrightness(double value) async {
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
      Log.quickMenu.warning('brightness: backlight unreadable', e);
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
      Log.quickMenu.warning('brightness: write ${b.name}=$raw failed', e);
      throw QuickSettingsException(QuickSetting.brightness, '$e');
    }
  }

  @override
  Future<void> setVolume(double value) => _volumeWrites(value);

  Future<void> _writeVolume(double value) async {
    final argv = volumeSetArgv(value);
    try {
      await _run.checked(argv);
    } on CommandException catch (e) {
      Log.quickMenu.warning('volume: ${argv.join(' ')} failed', e);
      throw QuickSettingsException(QuickSetting.volume, e.message);
    }
  }

  @override
  Future<void> setPerformanceProfile(String id) =>
      _manager(QuickSetting.performanceProfile, (m) => m.setProfile(id));

  @override
  Future<void> setTdp(int watts) => _tdpWrites(watts);

  Future<void> _writeTdp(int watts) =>
      _manager(QuickSetting.tdp, (m) => m.setTdp(watts));

  @override
  Future<void> setGpuClock(int? mhz) => _manager(
    QuickSetting.gpuClock,
    (m) => mhz == null ? m.resetGpuClock() : m.setGpuClock(mhz),
  );

  Future<void> _manager(
    QuickSetting setting,
    Future<void> Function(SteamOsManagerSource) call,
  ) async {
    final manager = steamos;
    if (manager == null) {
      Log.perf.warning('steamos-manager: ${setting.name} unavailable');
      throw QuickSettingsException(setting, 'steamos-manager is not available');
    }
    try {
      await call(manager);
      Log.perf.info('steamos-manager: ${setting.name} applied');
    } on Object catch (e) {
      Log.perf.warning('steamos-manager: ${setting.name} failed', e);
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
