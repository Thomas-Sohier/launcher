// Réglages d'affichage Linux/gamescope : propriétés CARDINAL de la fenêtre
// racine de la session X11 (atomes relevés sur la Legion Go, gamescope
// 3.17), et fichier `$RADV_FORCE_VRS_CONFIG_FILE` pour le VRS. La session X11
// et l'accès disque sont injectés ; la traduction vers le contrat est pure.

import 'dart:io';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/gamescope/shared_x11_session.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';
import 'package:switch_launcher/src/shared/system/perf_file.dart';

class LinuxDisplayPerf implements DisplayPerfPort {
  LinuxDisplayPerf({
    SharedX11Session? session,
    Future<X11Session> Function()? openSession,
    bool ownsSession = true,
    this.vrsConfigPath,
    PerfFileWriter? writer,
    PerfFileReader? reader,
    CommandRunner? runner,
  }) : assert(
         session != null || openSession != null,
         'Provide either session or openSession',
       ),
       _session = session ?? SharedX11Session(openSession!),
       _ownsSession = ownsSession,
       _write = writer ?? writePerfFile,
       _read = reader ?? readPerfFile,
       _run = runner ?? Process.run;

  static const fpsLimitAtom = 'GAMESCOPE_FPS_LIMIT';
  static const refreshAtom = 'GAMESCOPE_DYNAMIC_REFRESH';
  static const filterAtom = 'GAMESCOPE_NEW_SCALING_FILTER';
  static const scalerAtom = 'GAMESCOPE_NEW_SCALING_SCALER';
  static const sharpnessAtom = 'GAMESCOPE_SHARPNESS';
  static const tearingAtom = 'GAMESCOPE_ALLOW_TEARING';
  static const pidAtom = 'GAMESCOPE_PID';
  static const externalAtom = 'GAMESCOPE_DISPLAY_IS_EXTERNAL';
  static const activeRateAtom = 'GAMESCOPE_DISPLAY_REFRESH_RATE_FEEDBACK';

  /// Null quand la session n'exporte pas le fichier VRS.
  final String? vrsConfigPath;
  final SharedX11Session _session;
  final bool _ownsSession;
  final PerfFileWriter _write;
  final PerfFileReader _read;
  final CommandRunner _run;

  @override
  Future<void> dispose() async {
    if (!_ownsSession) return;
    try {
      await _session.close();
    } on Object catch (e) {
      Log.perf.warning('X11 session close failed', e);
    }
  }

  /// [absent] : la valeur que gamescope applique tant que personne n'a écrit la
  /// propriété. Nul seulement si la session est injoignable.
  Future<int?> _get(String atom, int absent) async {
    try {
      final x = await _session.open();
      final v = await x.readCardinals(x.rootWindow, atom);
      return v == null || v.isEmpty ? absent : v.first;
    } on Object {
      return null;
    }
  }

  Future<void> _set(DisplayPerfSetting setting, String atom, int value) async {
    try {
      final x = await _session.open();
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
      _readScreenRates(),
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
      screenRates: r[7]! as List<int>,
    );
  }

  @override
  Future<int?> readActiveRate() async {
    final hz = await _get(activeRateAtom, 0);
    return hz == null || hz <= 0 ? null : hz;
  }

  /// gamescope ne publie pas ces fréquences : elles sont dans ses arguments,
  /// et ne valent que pour l'écran intégré.
  Future<List<int>> _readScreenRates() async {
    final pid = await _get(pidAtom, 0);
    if (pid == null || pid == 0 || await _get(externalAtom, 0) != 0) {
      return const [];
    }
    try {
      return parseScreenRates(
        await _read(p.join('/proc', '$pid', 'cmdline')) ?? '',
      );
    } on Object {
      return const [];
    }
  }

  static List<int> parseScreenRates(String cmdline) {
    final args = cmdline.split('\x00');
    final i = args.indexOf('--custom-refresh-rates');
    if (i < 0 || i + 1 >= args.length) return const [];
    return [
      for (final rate in args[i + 1].split(','))
        if (int.tryParse(rate) case final hz? when hz > 0) hz,
    ];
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

  /// gamescope 3.17 oublie la propriété à l'image suivante : seule sa commande
  /// tient. Elle passe aussi l'écran à une fréquence multiple de la limite
  /// quand il en a une. La propriété, écrite ensuite, sert à relire la valeur.
  @override
  Future<void> setFpsLimit(int fps) async {
    final value = fps.clamp(0, 1000);
    try {
      await _run.checked(['gamescopectl', 'debug_set_fps_limit', '$value']);
    } on CommandException catch (e) {
      Log.perf.warning('display fpsLimit = $value failed', e);
      throw DisplayPerfException(DisplayPerfSetting.fpsLimit, e.message);
    }
    await _set(DisplayPerfSetting.fpsLimit, fpsLimitAtom, value);
  }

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
  Future<void> setAllowTearing({required bool allow}) =>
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
