// Réglages rapides Linux : steamos-manager (profil, TDP), logind
// (luminosité), wpctl (volume). Les accès D-Bus et disque sont injectés ;
// la traduction vers le contrat est pure.

import 'dart:io';
import 'dart:math' as math;

import 'package:switch_launcher/src/features/quick_menu/application/backlight.dart';
import 'package:switch_launcher/src/features/quick_menu/application/cpu_control_source.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/steamos_manager_source.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxQuickSettings implements QuickSettingsPort {
  LinuxQuickSettings({
    this.steamos,
    this.cpu,
    this.logind,
    BacklightReader? backlight,
    CommandRunner? runner,
  }) : _backlight = backlight ?? SysfsBacklightReader(),
       _run = runner ?? Process.run;

  final SteamOsManagerSource? steamos;
  final CpuControlSource? cpu;
  final LogindBrightnessSink? logind;
  final BacklightReader _backlight;
  final CommandRunner _run;

  late final _brightnessWrites = LatestWins<double>(_writeBrightness);
  late final _volumeWrites = LatestWins<double>(_writeVolume);
  late final _tdpWrites = LatestWins<int>(_writeTdp);
  late final _gpuClockWrites = LatestWins<({int? mhz})>(
    (req) => _writeGpuClock(req.mhz),
  );
  late final _coresWrites = LatestWins<int>(_writeCpuCores);

  int? _observedGpuMin;
  int? _observedGpuMax;

  /// argv fixes de `wpctl` (aucune valeur d'utilisateur concaténée).
  static const sink = '@DEFAULT_AUDIO_SINK@';
  static List<String> volumeGetArgv() => ['wpctl', 'get-volume', sink];
  static List<String> volumeSetArgv(double v) => [
    'wpctl',
    'set-volume',
    sink,
    v.clamp(0.0, 1.0).toStringAsFixed(2),
  ];
  static List<String> volumeMuteArgv({required bool muted}) => [
    'wpctl',
    'set-mute',
    sink,
    if (muted) '1' else '0',
  ];

  @override
  Future<QuickSettings> read() async {
    final manager = steamos;
    final cpuSource = cpu;
    final results = await Future.wait<Object?>([
      _readVolume(),
      _readBrightness(),
      if (manager != null) _readProfiles(manager),
      if (manager != null) _readTdp(manager),
      if (manager != null) _readGpuClock(manager),
      _readCpuBoost(manager, cpuSource),
      _readSmt(cpuSource),
      _readCores(cpuSource),
    ]);
    var i = 2;
    final profiles = manager == null
        ? (profiles: const <String>[], profile: null as String?)
        : results[i++]! as ({List<String> profiles, String? profile});
    final tdp = manager == null
        ? null
        : results[i++] as ({int min, int max, int current})?;
    final gpu = manager == null ? null : results[i++] as GpuClockInfo?;
    final cpuBoost = results[i++] as bool?;
    final smtEnabled = results[i++] as bool?;
    final cores = results[i] as ({int count, int enabled})?;
    final volumeState = results[0] as ({double volume, bool muted})?;
    return QuickSettings(
      brightness: results[1] as double?,
      volume: volumeState?.volume,
      volumeMuted: volumeState?.muted ?? false,
      profiles: profiles.profiles,
      profile: profiles.profile,
      tdp: _range(tdp),
      gpuClock: gpu == null ? null : _normalizeGpuClock(gpu),
      cpuBoost: cpuBoost,
      smtEnabled: smtEnabled,
      cpuCores: cores == null
          ? null
          : CpuCoresRange(
              min: cores.count >= 2 ? 2 : 1,
              max: cores.count,
              current: cores.enabled,
            ),
    );
  }

  Future<bool?> _readCpuBoost(
    SteamOsManagerSource? manager,
    CpuControlSource? cpuSource,
  ) async {
    if (manager != null) {
      try {
        final v = await manager.cpuBoost();
        if (v != null) return v;
      } on Object {
        // Fallback to PowerStation below.
      }
    }
    if (cpuSource != null) {
      try {
        return await cpuSource.boostEnabled();
      } on Object {
        return null;
      }
    }
    return null;
  }

  Future<bool?> _readSmt(CpuControlSource? cpuSource) async {
    if (cpuSource == null) return null;
    try {
      return await cpuSource.smtEnabled();
    } on Object {
      return null;
    }
  }

  Future<({int count, int enabled})?> _readCores(
    CpuControlSource? cpuSource,
  ) async {
    if (cpuSource == null) return null;
    try {
      return await cpuSource.cores();
    } on Object {
      return null;
    }
  }

  Future<GpuClockInfo?> _readGpuClock(SteamOsManagerSource manager) async {
    try {
      return await manager.gpuClock();
    } on Object {
      return null;
    }
  }

  Future<({double volume, bool muted})?> _readVolume() async {
    try {
      return parseWpctlVolumeState(await _run.checked(volumeGetArgv()));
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
    if (cpu case final source?) _close('powerstation-cpu', source.close),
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

  @override
  Future<void> setVolumeMuted({required bool muted}) async {
    final argv = volumeMuteArgv(muted: muted);
    try {
      await _run.checked(argv);
    } on CommandException catch (e) {
      Log.quickMenu.warning('volume mute: ${argv.join(' ')} failed', e);
      throw QuickSettingsException(QuickSetting.volume, e.message);
    }
  }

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

  GpuClockRange _normalizeGpuClock(GpuClockInfo gpu) {
    final prevMax = _observedGpuMax;
    if (prevMax == null || gpu.max > prevMax) {
      _observedGpuMax = gpu.max;
    }
    final effectiveMax = math.max(_observedGpuMax ?? gpu.max, gpu.max);
    final prevMin = _observedGpuMin;
    if (prevMin == null) {
      _observedGpuMin = math.min(gpu.min, effectiveMax);
    } else if (gpu.manual && gpu.min > prevMin && gpu.min <= effectiveMax) {
      _observedGpuMin = gpu.min;
    }
    final effectiveMin = math.min(_observedGpuMin ?? gpu.min, effectiveMax);
    return GpuClockRange(
      min: effectiveMin,
      max: effectiveMax,
      current: gpu.current.clamp(effectiveMin, effectiveMax),
      manual: gpu.manual,
    );
  }

  @override
  Future<void> setGpuClock(int? mhz) => _gpuClockWrites((mhz: mhz));

  Future<void> _writeGpuClock(int? mhz) async {
    final manager = steamos;
    if (manager == null) {
      Log.perf.warning('steamos-manager: gpuClock unavailable');
      throw const QuickSettingsException(
        QuickSetting.gpuClock,
        'steamos-manager is not available',
      );
    }
    if (mhz == null) {
      return _manager(QuickSetting.gpuClock, (m) => m.resetGpuClock());
    }
    final min = _observedGpuMin;
    final max = _observedGpuMax;
    final clamped = (min != null && max != null && min <= max)
        ? mhz.clamp(min, max)
        : mhz;
    try {
      await manager.setGpuClock(clamped);
      Log.perf.info('steamos-manager: gpuClock = $clamped MHz');
    } on Object catch (e) {
      // On Legion Go / amdgpu, auto mode may advertise a lower minimum (e.g.
      // 800 MHz) than manual mode accepts (e.g. 1100 MHz). Re-read once to
      // learn the real floor without shrinking max, and silently retry.
      final fresh = await _readGpuClock(manager);
      if (fresh != null) {
        final range = _normalizeGpuClock(fresh);
        if (fresh.min > clamped && fresh.min <= range.max) {
          _observedGpuMin = fresh.min;
        }
        final retryTarget = (_observedGpuMin ?? fresh.min).clamp(
          range.min,
          range.max,
        );
        if (retryTarget > clamped) {
          try {
            await manager.setGpuClock(retryTarget);
            Log.perf.info(
              'steamos-manager: gpuClock adjusted from $clamped to '
              '$retryTarget MHz',
            );
            return;
          } on Object catch (retryError) {
            Log.perf.warning(
              'steamos-manager: gpuClock retry ($retryTarget MHz) failed',
              retryError,
            );
            throw QuickSettingsException(QuickSetting.gpuClock, '$retryError');
          }
        }
      }
      Log.perf.warning('steamos-manager: gpuClock failed', e);
      throw QuickSettingsException(QuickSetting.gpuClock, '$e');
    }
  }

  @override
  Future<void> setCpuBoost({required bool enabled}) async {
    final manager = steamos;
    if (manager != null) {
      try {
        await manager.setCpuBoost(enabled: enabled);
        Log.perf.info('steamos-manager: cpuBoost = $enabled');
        return;
      } on Object catch (e) {
        if (cpu == null) {
          Log.perf.warning('steamos-manager: cpuBoost failed', e);
          throw QuickSettingsException(QuickSetting.cpuBoost, '$e');
        }
        Log.perf.warning(
          'steamos-manager: cpuBoost failed, falling back to PowerStation',
          e,
        );
      }
    }
    await _cpu(
      QuickSetting.cpuBoost,
      (c) => c.setBoostEnabled(enabled: enabled),
    );
  }

  @override
  Future<void> setSmt({required bool enabled}) =>
      _cpu(QuickSetting.smt, (c) => c.setSmtEnabled(enabled: enabled));

  @override
  Future<void> setCpuCores(int count) => _coresWrites(count);

  Future<void> _writeCpuCores(int count) =>
      _cpu(QuickSetting.cpuCores, (c) => c.setCoresEnabled(count));

  Future<void> _cpu(
    QuickSetting setting,
    Future<void> Function(CpuControlSource) call,
  ) async {
    final source = cpu;
    if (source == null) {
      Log.perf.warning('powerstation-cpu: ${setting.name} unavailable');
      throw QuickSettingsException(
        setting,
        'PowerStation CPU control is not available',
      );
    }
    try {
      await call(source);
      Log.perf.info('powerstation-cpu: ${setting.name} applied');
    } on Object catch (e) {
      Log.perf.warning('powerstation-cpu: ${setting.name} failed', e);
      throw QuickSettingsException(setting, '$e');
    }
  }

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

/// `Volume: 0.45` ou `Volume: 0.45 [MUTED]` → (volume: 0.45, muted: ...).
({double volume, bool muted})? parseWpctlVolumeState(String out) {
  final m = RegExp(r'Volume:\s*([0-9]+(?:\.[0-9]+)?)').firstMatch(out);
  final v = m == null ? null : double.tryParse(m.group(1)!);
  if (v == null) return null;
  return (volume: v.clamp(0.0, 1.0), muted: out.contains('[MUTED]'));
}

/// `Volume: 0.45` ou `Volume: 0.45 [MUTED]` → 0.45 ; null si illisible.
double? parseWpctlVolume(String out) => parseWpctlVolumeState(out)?.volume;
