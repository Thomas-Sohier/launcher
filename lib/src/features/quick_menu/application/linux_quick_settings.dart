// Réglages rapides Linux : steamos-manager (profil, TDP), logind
// (luminosité), wpctl (volume). Les accès D-Bus et disque sont injectés ;
// la traduction vers le contrat est pure.

import 'dart:async';
import 'dart:io';

import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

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

  /// Null si l'interface GPU n'est pas exposée.
  Future<GpuClockInfo?> gpuClock();

  /// Passe le niveau GPU en `manual` puis fixe la fréquence (MHz).
  Future<void> setGpuClock(int mhz);

  /// Rend la main au pilote (niveau `auto`).
  Future<void> resetGpuClock();
}

/// Fréquence GPU manuelle : bornes et valeur en MHz, [manual] = niveau
/// `manual` actif.
class GpuClockInfo {
  const GpuClockInfo({
    required this.min,
    required this.max,
    required this.current,
    required this.manual,
  });
  final int min;
  final int max;
  final int current;
  final bool manual;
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

/// Une écriture en vol au plus ; pendant ce temps seule la dernière valeur
/// demandée est gardée. Les appelants superseded reçoivent le résultat de
/// l'écriture qui les remplace.
class _LatestWins<T> {
  _LatestWins(this._write);
  final Future<void> Function(T value) _write;
  bool _busy = false;
  ({T value})? _pending;
  Completer<void>? _pendingDone;

  Future<void> call(T value) {
    if (_busy) {
      _pending = (value: value);
      return (_pendingDone ??= Completer<void>()).future;
    }
    return _run(value);
  }

  Future<void> _run(T first) async {
    _busy = true;
    try {
      await _write(first);
    } finally {
      final next = _pending;
      final done = _pendingDone;
      _pending = null;
      _pendingDone = null;
      if (next == null) {
        _busy = false;
      } else {
        // Chaîne : la suivante part tout de suite, son résultat va à `done`.
        unawaited(
          _run(next.value).then(
            (_) => done?.complete(),
            onError: (Object e, StackTrace st) => done?.completeError(e, st),
          ),
        );
      }
    }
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

  late final _brightnessWrites = _LatestWins<double>(_writeBrightness);
  late final _volumeWrites = _LatestWins<double>(_writeVolume);
  late final _tdpWrites = _LatestWins<int>(_writeTdp);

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
      tdp: tdp == null
          ? null
          : TdpRange(min: tdp.min, max: tdp.max, current: tdp.current),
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
      final r = await _run('wpctl', volumeGetArgv().sublist(1));
      return r.exitCode == 0 ? parseWpctlVolume('${r.stdout}') : null;
    } on Object {
      return null;
    }
  }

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
    final ProcessResult r;
    try {
      r = await _run(argv.first, argv.sublist(1));
    } on ProcessException catch (e) {
      Log.quickMenu.warning('volume: ${argv.first} failed', e);
      throw QuickSettingsException(QuickSetting.volume, e.message);
    }
    if (r.exitCode != 0) {
      final reason = '${r.stderr}'.trim();
      Log.quickMenu.warning(
        'volume: ${argv.join(' ')} exit ${r.exitCode}: $reason',
      );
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
