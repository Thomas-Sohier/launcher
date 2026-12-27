// Linux PipeWire audio output switcher via `wpctl status` and
// `wpctl set-default <id>`. `pw-dump` tells what each output is (speakers,
// headphones, HDMI…); without it, the name alone decides.
//
// Reads both `Sinks:` and `Filters:` (`[Audio/Sink]`) under the `Audio`
// section so PipeWire filter-chain EQ sinks (e.g. `Legion GO` on Legion Go)
// are preserved alongside physical sinks.

import 'dart:convert';
import 'dart:io';

import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxAudioRoute implements AudioRoutePort {
  LinuxAudioRoute({CommandRunner? runner}) : _run = runner ?? Process.run;

  final CommandRunner _run;

  static const statusArgv = ['wpctl', 'status'];
  static const dumpArgv = ['pw-dump'];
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

      routes.add(
        AudioRoute(
          id: id,
          name: rest,
          isDefault: isDefault,
          kind: _kindOfName(rest),
        ),
      );
    }

    return List.unmodifiable(routes);
  }

  static final _kindPatterns = {
    AudioRouteKind.display: RegExp(
      r'hdmi|displayport|\bdp\b',
      caseSensitive: false,
    ),
    AudioRouteKind.headphones: RegExp(
      'headphone|headset|casque',
      caseSensitive: false,
    ),
    AudioRouteKind.speakers: RegExp(
      'speaker|haut-parleur',
      caseSensitive: false,
    ),
  };

  static AudioRouteKind _kindOfName(String name) => _kindPatterns.entries
      .firstWhere(
        (entry) => entry.value.hasMatch(name),
        orElse: () => MapEntry(AudioRouteKind.other, RegExp('')),
      )
      .key;

  /// [routes] with the kind and the device name `pw-dump` gives them. A route
  /// it says nothing about stays as it is.
  static List<AudioRoute> describe(List<AudioRoute> routes, String dump) {
    final objects = <String, Map<String, Object?>>{
      for (final object in _maps(jsonDecode(dump)))
        '${object['id']}': _map(object['info']),
    };
    return List.unmodifiable([
      for (final route in routes)
        switch (_describe(route.id, objects)) {
          (:final kind, :final name) when kind != AudioRouteKind.other =>
            AudioRoute(
              id: route.id,
              name: name,
              isDefault: route.isDefault,
              kind: kind,
            ),
          _ => route,
        },
    ]);
  }

  static ({AudioRouteKind kind, String name}) _describe(
    String id,
    Map<String, Map<String, Object?>> objects,
  ) {
    final node = _map(objects[id]?['props']);
    final description = '${node['node.description'] ?? ''}';
    // An equaliser or another filter: it is what it plays through.
    if (node['node.virtual'] == true) {
      final target = '${node['node.driver-id']}';
      final through = target == id
          ? const <String, Object?>{}
          : _map(objects[target]?['props']);
      return (
        kind:
            through['media.class'] == 'Audio/Sink' &&
                through['node.virtual'] != true
            ? _describe(target, objects).kind
            : AudioRouteKind.other,
        name: description,
      );
    }
    if (node['device.api'] == 'bluez5') {
      return (kind: AudioRouteKind.bluetooth, name: description);
    }
    final device = objects['${node['device.id']}'];
    final port = _portInfo(device, node['card.profile.device']);
    final usb =
        (node['device.bus'] ?? _map(device?['props'])['device.bus']) == 'usb';
    final kind = switch (port['port.type']) {
      'hdmi' ||
      'displayport' ||
      'tv' ||
      'video-display' => AudioRouteKind.display,
      'headphones' || 'headset' => AudioRouteKind.headphones,
      _ when usb => AudioRouteKind.usb,
      'speaker' => AudioRouteKind.speakers,
      _ => AudioRouteKind.other,
    };
    return (
      kind: kind,
      name: switch (kind) {
        // The name the screen gives itself; some only answer "HDMI".
        AudioRouteKind.display => switch ('${port['device.product.name'] ?? ''}'
            .trim()) {
          final screen when _kindOfName(screen) == AudioRouteKind.display => '',
          final screen => screen,
        },
        // The built-in sound chip: its name tells the player nothing.
        _ when !usb => '',
        _ => description,
      },
    );
  }

  /// Properties of the output port in use on [device] for the sink numbered
  /// [profileDevice], such as `port.type`: PipeWire lists them flat, after
  /// their count.
  static Map<String, Object?> _portInfo(
    Map<String, Object?>? device,
    Object? profileDevice,
  ) {
    for (final route in _maps(_map(device?['params'])['Route'])) {
      if (route['direction'] != 'Output' || route['device'] != profileDevice) {
        continue;
      }
      if (route['info'] case final List<Object?> info) {
        return {
          for (var i = 1; i + 1 < info.length; i += 2)
            '${info[i]}': info[i + 1],
        };
      }
    }
    return const {};
  }

  static Map<String, Object?> _map(Object? value) =>
      value is Map<String, Object?> ? value : const {};

  static Iterable<Map<String, Object?>> _maps(Object? value) =>
      value is List<Object?>
      ? value.whereType<Map<String, Object?>>()
      : const [];

  @override
  Future<List<AudioRoute>> listRoutes() async {
    final (status, dump) = await (_read(statusArgv), _read(dumpArgv)).wait;
    if (status == null) return const [];
    final routes = parseStatus(status);
    if (dump == null) return routes;
    try {
      return describe(routes, dump);
    } on FormatException catch (e) {
      Log.audio.warning('pw-dump: unreadable output', e);
      return routes;
    }
  }

  /// Output of [argv]; null when it is missing or fails.
  Future<String?> _read(List<String> argv) async {
    try {
      final result = await _run(argv.first, argv.sublist(1));
      return result.exitCode == 0 ? '${result.stdout}' : null;
    } on Object catch (e) {
      Log.audio.fine('${argv.first}: not available ($e)');
      return null;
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
