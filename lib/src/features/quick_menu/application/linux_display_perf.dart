// Réglages d'affichage Linux/gamescope : propriétés CARDINAL de la fenêtre
// racine de la session X11 (atomes relevés sur la Legion Go, gamescope
// 3.17), et fichier `$RADV_FORCE_VRS_CONFIG_FILE` pour le VRS. La session X11
// et l'accès disque sont injectés ; la traduction vers le contrat est pure.

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_perf_overlay.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class LinuxDisplayPerf implements DisplayPerfPort {
  LinuxDisplayPerf({
    required Future<X11Session> Function() openSession,
    this.vrsConfigPath,
    PerfFileWriter? writer,
    PerfFileReader? reader,
  }) : _open = openSession,
       _write = writer ?? writePerfFile,
       _read = reader ?? readPerfFile;

  static const fpsLimitAtom = 'GAMESCOPE_FPS_LIMIT';
  static const refreshAtom = 'GAMESCOPE_DYNAMIC_REFRESH';
  static const filterAtom = 'GAMESCOPE_NEW_SCALING_FILTER';
  static const scalerAtom = 'GAMESCOPE_NEW_SCALING_SCALER';
  static const sharpnessAtom = 'GAMESCOPE_SHARPNESS';
  static const tearingAtom = 'GAMESCOPE_ALLOW_TEARING';

  /// Null quand la session n'exporte pas le fichier VRS.
  final String? vrsConfigPath;
  final Future<X11Session> Function() _open;
  final PerfFileWriter _write;
  final PerfFileReader _read;
  Future<X11Session>? _session;

  Future<X11Session> _x11() => _session ??= _open().catchError((Object e) {
    _session = null;
    throw e;
  });

  @override
  Future<void> dispose() async {
    final s = _session;
    _session = null;
    if (s == null) return;
    try {
      await (await s).close();
    } on Object catch (e) {
      Log.perf.warning('X11 session close failed', e);
    }
  }

  /// [absent] : la valeur que gamescope applique tant que personne n'a écrit la
  /// propriété. Nul seulement si la session est injoignable.
  Future<int?> _get(String atom, int absent) async {
    try {
      final x = await _x11();
      final v = await x.readCardinals(x.rootWindow, atom);
      return v == null || v.isEmpty ? absent : v.first;
    } on Object {
      return null;
    }
  }

  Future<void> _set(DisplayPerfSetting setting, String atom, int value) async {
    try {
      final x = await _x11();
      await x.writeCardinals(x.rootWindow, atom, [value]);
    } on Object catch (e) {
      Log.perf.warning('display ${setting.name} = $value failed', e);
      throw DisplayPerfException(setting, '$e');
    }
  }

  @override
  Future<DisplayPerfState> read() async {
    final r = await Future.wait<Object?>([
      _get(fpsLimitAtom, 0),
      _get(refreshAtom, 0),
      _get(filterAtom, 0),
      _get(scalerAtom, 0),
      _get(sharpnessAtom, _defaultRawSharpness),
      _get(tearingAtom, 0),
      _readVrs(),
    ]);
    final filter = r[2] as int?;
    final scaler = r[3] as int?;
    final tearing = r[5] as int?;
    return DisplayPerfState(
      fpsLimit: r[0] as int?,
      refreshRate: r[1] as int?,
      scalingFilter: _at(ScalingFilter.values, filter),
      scalingMode: _at(ScalingMode.values, scaler),
      sharpness: _flipSharpness(r[4] as int?),
      allowTearing: tearing == null ? null : tearing != 0,
      vrs: r[6] as VrsMode?,
    );
  }

  static const _defaultRawSharpness = 2;

  /// gamescope compte à l'envers (0 = le plus net) ; la conversion est sa
  /// propre réciproque.
  static int? _flipSharpness(int? value) => value == null
      ? null
      : DisplayPerfPort.maxSharpness -
            value.clamp(0, DisplayPerfPort.maxSharpness);

  static T? _at<T>(List<T> values, int? i) =>
      i == null || i < 0 || i >= values.length ? null : values[i];

  Future<VrsMode?> _readVrs() async {
    final path = vrsConfigPath;
    if (path == null) return null;
    try {
      final content = await _read(path);
      if (content == null) return null;
      return content.trim() == vrsContent(VrsMode.x2).trim()
          ? VrsMode.x2
          : VrsMode.off;
    } on Object {
      return null;
    }
  }

  static String vrsContent(VrsMode mode) => switch (mode) {
    VrsMode.off => '1x1',
    VrsMode.x2 => '2x2',
  };

  @override
  Future<void> setFpsLimit(int fps) =>
      _set(DisplayPerfSetting.fpsLimit, fpsLimitAtom, fps.clamp(0, 1000));

  @override
  Future<void> setRefreshRate(int hz) =>
      _set(DisplayPerfSetting.refreshRate, refreshAtom, hz.clamp(0, 1000));

  @override
  Future<void> setScalingFilter(ScalingFilter filter) =>
      _set(DisplayPerfSetting.scalingFilter, filterAtom, filter.index);

  @override
  Future<void> setScalingMode(ScalingMode mode) =>
      _set(DisplayPerfSetting.scalingMode, scalerAtom, mode.index);

  @override
  Future<void> setSharpness(int level) =>
      _set(DisplayPerfSetting.sharpness, sharpnessAtom, _flipSharpness(level)!);

  @override
  Future<void> setAllowTearing(bool allow) =>
      _set(DisplayPerfSetting.allowTearing, tearingAtom, allow ? 1 : 0);

  @override
  Future<void> setVrs(VrsMode mode) async {
    final path = vrsConfigPath;
    if (path == null) {
      throw const DisplayPerfException(
        DisplayPerfSetting.vrs,
        'No VRS configuration file',
      );
    }
    try {
      await _write(path, vrsContent(mode));
    } on Object catch (e) {
      Log.perf.warning('VRS $mode failed (config $path)', e);
      throw DisplayPerfException(DisplayPerfSetting.vrs, '$e');
    }
  }
}
