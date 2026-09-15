import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';

const int moonlightHelperSchema = 1;
const int _maxHelperOutput = 1024 * 1024;

class MoonlightHelperException implements Exception {
  const MoonlightHelperException(this.message, {this.exitCode});
  final String message;
  final int? exitCode;
  @override
  String toString() => 'MoonlightHelperException: $message';
}

@immutable
class MoonlightApplication {
  const MoonlightApplication(
      {required this.id, required this.title, this.artwork});
  final int id;
  final String title;
  final Uri? artwork;

  @override
  bool operator ==(Object other) =>
      other is MoonlightApplication &&
      id == other.id &&
      title == other.title &&
      artwork == other.artwork;

  @override
  int get hashCode => Object.hash(id, title, artwork);
}

@immutable
class DiscoveredMoonlightHost {
  const DiscoveredMoonlightHost({required this.address, required this.name});
  final String address;
  final String name;
}

typedef HelperRunner = Future<ProcessResult> Function(
    String executable, List<String> arguments);

/// Validated JSON/process boundary to the GPL native helper.
class MoonlightHelperClient {
  MoonlightHelperClient(
      {String? executable,
      HelperRunner? runner,
      this.timeout = const Duration(seconds: 10)})
      : executable = executable ?? resolveExecutable(),
        _runner = runner ?? Process.run;

  final String executable;
  final HelperRunner _runner;
  final Duration timeout;

  static String resolveExecutable() {
    final override = Platform.environment['LAUNCHER_MOONLIGHT_HELPER'];
    if (override != null && override.isNotEmpty) return override;
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final bundled = '$executableDir/libexec/launcher-moonlight-helper';
    if (File(bundled).existsSync()) return bundled;
    return 'launcher-moonlight-helper';
  }

  Future<Map<String, dynamic>> _invoke(List<String> arguments) async {
    late ProcessResult result;
    try {
      result = await _runner(executable, arguments).timeout(timeout);
    } on TimeoutException {
      throw MoonlightHelperException(
          'Helper timed out after ${timeout.inSeconds}s');
    }
    final stdout = '${result.stdout}';
    if (stdout.length > _maxHelperOutput) {
      throw const MoonlightHelperException('Helper response is too large');
    }
    if (result.exitCode != 0) {
      final diagnostic = '${result.stderr}'.trim();
      throw MoonlightHelperException(
          diagnostic.isEmpty ? 'Helper failed' : diagnostic,
          exitCode: result.exitCode);
    }
    try {
      final value = jsonDecode(stdout);
      if (value is! Map<String, dynamic> ||
          value['schema'] != moonlightHelperSchema) {
        throw const FormatException('Unsupported helper schema');
      }
      return value;
    } on FormatException catch (error) {
      throw MoonlightHelperException('Invalid helper JSON: $error');
    }
  }

  Future<List<DiscoveredMoonlightHost>> discover() async {
    final json = await _invoke(const ['discover']);
    final hosts = json['hosts'];
    if (hosts is! List) {
      throw const MoonlightHelperException('Missing hosts array');
    }
    return hosts.map((raw) {
      if (raw is! Map || raw['address'] is! String || raw['name'] is! String) {
        throw const MoonlightHelperException('Invalid host object');
      }
      return DiscoveredMoonlightHost(
          address: raw['address'] as String, name: raw['name'] as String);
    }).toList(growable: false);
  }

  Future<List<MoonlightApplication>> applications(String host) async {
    final json = await _invoke(['apps', '--host', host]);
    final apps = json['applications'];
    if (apps is! List) {
      throw const MoonlightHelperException('Missing applications array');
    }
    return apps.map((raw) {
      if (raw is! Map || raw['id'] is! int || raw['title'] is! String) {
        throw const MoonlightHelperException('Invalid application object');
      }
      final artwork = raw['artwork'];
      return MoonlightApplication(
          id: raw['id'] as int,
          title: raw['title'] as String,
          artwork: artwork is String && artwork.isNotEmpty
              ? Uri.file(artwork)
              : null);
    }).toList(growable: false);
  }

  Future<Uri?> artwork(String host, int appId, String output) async {
    final json = await _invoke(
        ['artwork', '--host', host, '--app-id', '$appId', '--output', output]);
    final path = json['path'];
    return path is String && path.isNotEmpty ? Uri.file(path) : null;
  }

  Future<void> pair(String host, String pin) async {
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw const MoonlightHelperException(
          'Pairing PIN must contain four digits');
    }
    final json = await _invoke(['pair', '--host', host, '--pin', pin]);
    if (json['paired'] != true) {
      throw const MoonlightHelperException('Pairing was not confirmed');
    }
  }
}
