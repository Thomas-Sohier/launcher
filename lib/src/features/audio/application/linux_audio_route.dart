// Linux PipeWire audio output switcher via `wpctl status` and
// `wpctl set-default <id>`.
//
// Reads both `Sinks:` and `Filters:` (`[Audio/Sink]`) under the `Audio`
// section so PipeWire filter-chain EQ sinks (e.g. `Legion GO` on Legion Go)
// are preserved alongside physical sinks.

import 'dart:io';

import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxAudioRoute implements AudioRoutePort {
  LinuxAudioRoute({CommandRunner? runner}) : _run = runner ?? Process.run;

  final CommandRunner _run;

  static const statusArgv = ['wpctl', 'status'];
  static List<String> setDefaultArgv(String id) => ['wpctl', 'set-default', id];

  static final _sectionHeader = RegExp(r'^[├└│─\s]*([A-Za-z]+):\s*$');
  static final _nodeLine = RegExp(r'^[\s│├└─]*(\*)?\s*(\d+)\.\s+(.+)$');
  static final _trailingTags = RegExp(r'\s*\[[^\]]*\]\s*$');

  /// Parses `wpctl status` output into selectable audio output sinks.
  static List<AudioRoute> parseStatus(String output) {
    final routes = <AudioRoute>[];
    var inAudio = false;
    String? subsection;

    for (final rawLine in output.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      // Top-level domain headers have no box-drawing prefix.
      if (!rawLine.startsWith(' ') &&
          !rawLine.startsWith('│') &&
          !rawLine.startsWith('├') &&
          !rawLine.startsWith('└')) {
        inAudio = trimmed == 'Audio';
        subsection = null;
        continue;
      }
      if (!inAudio) continue;

      final headerMatch = _sectionHeader.firstMatch(rawLine);
      if (headerMatch != null) {
        subsection = headerMatch.group(1);
        continue;
      }

      if (subsection != 'Sinks' && subsection != 'Filters') continue;

      final nodeMatch = _nodeLine.firstMatch(rawLine);
      if (nodeMatch == null) continue;

      final isDefault = nodeMatch.group(1) == '*';
      final id = nodeMatch.group(2)!;
      var rest = nodeMatch.group(3)!.trim();

      if (subsection == 'Filters' && !rest.contains('[Audio/Sink]')) {
        continue;
      }

      // Strip trailing bracketed metadata such as `[vol: 0.40]`, `[MUTED]`,
      // or `[Audio/Sink]`.
      while (_trailingTags.hasMatch(rest)) {
        rest = rest.replaceFirst(_trailingTags, '').trim();
      }
      if (rest.isEmpty) continue;

      routes.add(AudioRoute(id: id, name: rest, isDefault: isDefault));
    }

    return List.unmodifiable(routes);
  }

  @override
  Future<List<AudioRoute>> listRoutes() async {
    try {
      final result = await _run(statusArgv.first, statusArgv.sublist(1));
      if (result.exitCode != 0) return const [];
      return parseStatus('${result.stdout}');
    } on Object {
      return const [];
    }
  }

  @override
  Future<void> setDefault(String id) async {
    final argv = setDefaultArgv(id);
    try {
      final result = await _run(argv.first, argv.sublist(1));
      if (result.exitCode != 0) {
        final detail = '${result.stderr}'.trim();
        throw AudioRouteException(
          detail.isEmpty
              ? 'wpctl set-default $id failed (${result.exitCode})'
              : detail,
        );
      }
    } on AudioRouteException {
      rethrow;
    } on Object catch (e) {
      throw AudioRouteException('Could not switch audio output: $e');
    }
  }
}
