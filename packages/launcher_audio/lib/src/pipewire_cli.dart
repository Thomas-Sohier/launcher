// Shared PipeWire / WirePlumber CLI client (`wpctl`, `pw-dump`).
//
// All argv lists are fixed literals (no shell interpolation). `ProgramProbe`
// avoids spawning processes when `wpctl` or `pw-dump` is missing; when a
// custom `runner` is supplied without a `probe` (typically in tests), calls go
// straight to the runner.

import 'dart:io';

import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';

final _log = Logger('audio');

/// `Volume: 0.45` or `Volume: 0.45 [MUTED]` -> (volume: 0.45, muted: ...).
({double volume, bool muted})? parseWpctlVolumeState(String out) {
  final m = RegExp(r'Volume:\s*([0-9]+(?:\.[0-9]+)?)').firstMatch(out);
  final v = m == null ? null : double.tryParse(m.group(1)!);
  if (v == null) return null;
  return (volume: v.clamp(0.0, 1.0), muted: out.contains('[MUTED]'));
}

class PipeWireCli {
  PipeWireCli({CommandRunner? runner, ProgramProbe? probe})
    : _run = runner ?? Process.run,
      _probe = probe ?? (runner == null ? ProgramProbe() : null);

  final CommandRunner _run;
  final ProgramProbe? _probe;

  static const defaultSink = '@DEFAULT_AUDIO_SINK@';
  static const defaultSource = '@DEFAULT_AUDIO_SOURCE@';

  static const statusArgv = ['wpctl', 'status'];
  static const dumpArgv = ['pw-dump'];
  static List<String> setDefaultArgv(String id) => ['wpctl', 'set-default', id];

  static List<String> volumeGetArgv([String target = defaultSink]) => [
    'wpctl',
    'get-volume',
    target,
  ];
  static List<String> volumeSetArgv(double v, [String target = defaultSink]) =>
      ['wpctl', 'set-volume', target, v.clamp(0.0, 1.0).toStringAsFixed(2)];
  static List<String> volumeMuteArgv({
    required bool muted,
    String target = defaultSink,
  }) => ['wpctl', 'set-mute', target, if (muted) '1' else '0'];

  static const microphoneGetArgv = ['wpctl', 'get-volume', defaultSource];
  static List<String> microphoneSetArgv({required bool on}) => [
    'wpctl',
    'set-mute',
    defaultSource,
    if (on) '0' else '1',
  ];

  Future<bool> hasWpctl() async {
    final probe = _probe;
    return probe == null || await probe.has('wpctl');
  }

  Future<bool> hasPwDump() async {
    final probe = _probe;
    return probe == null || await probe.has('pw-dump');
  }

  /// Reads volume and mute state for [target]; `null` when unavailable or
  /// unparseable.
  Future<({double volume, bool muted})?> getVolumeState({
    String target = defaultSink,
  }) async {
    if (!await hasWpctl()) return null;
    try {
      return parseWpctlVolumeState(await _run.checked(volumeGetArgv(target)));
    } on Object {
      return null;
    }
  }

  /// Sets volume (`0..1`) for [target]. Throws [CommandException] on failure.
  Future<void> setVolume(double value, {String target = defaultSink}) async {
    await _ensureWpctl();
    await _run.checked(volumeSetArgv(value, target));
  }

  /// Sets mute state for [target]. Throws [CommandException] on failure.
  Future<void> setMute({
    required bool muted,
    String target = defaultSink,
  }) async {
    await _ensureWpctl();
    await _run.checked(volumeMuteArgv(muted: muted, target: target));
  }

  /// Reads volume and mute state of the default audio source (microphone).
  Future<({double volume, bool muted})?> getMicrophoneState() =>
      getVolumeState(target: defaultSource);

  /// Unmutes (`on: true`) or mutes (`on: false`) the default audio source.
  /// Throws [CommandException] on failure.
  Future<void> setMicrophone({required bool on}) =>
      setMute(muted: !on, target: defaultSource);

  /// Output of `wpctl status`; `null` when unavailable or failing.
  Future<String?> readStatus() async {
    if (!await hasWpctl()) return null;
    return _read(statusArgv);
  }

  /// Output of `pw-dump`; `null` when unavailable or failing.
  Future<String?> readDump() async {
    if (!await hasPwDump()) return null;
    return _read(dumpArgv);
  }

  /// Switches the default audio node via `wpctl set-default <id>`.
  /// Throws [CommandException] when `wpctl` is missing or fails.
  Future<void> setDefault(String id) async {
    await _ensureWpctl();
    await _run.checked(setDefaultArgv(id));
  }

  Future<void> _ensureWpctl() async {
    if (!await hasWpctl()) {
      throw const CommandException('wpctl is not installed');
    }
  }

  Future<String?> _read(List<String> argv) async {
    try {
      final result = await _run(argv.first, argv.sublist(1));
      return result.exitCode == 0 ? '${result.stdout}' : null;
    } on Object catch (e) {
      _log.fine('${argv.first}: not available ($e)');
      return null;
    }
  }
}
