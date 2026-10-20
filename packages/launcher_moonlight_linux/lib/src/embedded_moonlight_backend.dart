import 'dart:io';

import 'package:launcher_moonlight/launcher_moonlight.dart';

/// Moonlight backend for Linux: Moonlight Embedded's `moonlight` CLI plus the
/// bundled native helper.
///
/// Both halves are Linux artefacts — the CLI from Moonlight Embedded 2.7.1
/// installed under `~/.local`, and `launcher-moonlight-helper` (in `libexec/`)
/// which speaks to Sunshine through libgamestream. They are composed here so
/// the rest of the launcher only sees [MoonlightPort]; a Qt-, Flatpak- or
/// in-process GameStream client would be another implementation of the same
/// contract, not edits scattered through the catalogue and Settings.
///
/// Both collaborators are injectable, so tests exercise this class without a
/// binary, a host or a network.
class EmbeddedMoonlightBackend implements MoonlightPort {
  EmbeddedMoonlightBackend(
      {MoonlightClient? client, MoonlightHelperClient? helper})
      : _client = client ?? MoonlightClient(executable: resolveExecutable()),
        _helper = helper ?? MoonlightHelperClient();

  final MoonlightClient _client;
  final MoonlightHelperClient _helper;

  /// `~/.local/bin/moonlight` when present — the prefix documented in the
  /// README — otherwise whatever `moonlight` is on `PATH`.
  static String resolveExecutable() {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      final local = '$home/.local/bin/moonlight';
      if (File(local).existsSync()) return local;
    }
    return 'moonlight';
  }

  /// Streaming runs the same CLI binary, but through the lifecycle layer so it
  /// gets its own process group; this is the command it must run.
  String get executable => _client.executable;

  @override
  Future<String> version() => _client.version();

  @override
  Future<String?> discoverHost() => _client.discoverHost();

  @override
  Future<List<MoonlightApplication>> applications(String host) =>
      _guard(() => _helper.applications(host));

  /// Box art as data. The helper only knows how to write a file: this method
  /// owns that detail (temporary directory, read, cleanup), so the caller
  /// receives bytes and decides itself where — and whether — to cache them.
  @override
  Future<MoonlightArtwork?> artwork(String host, int applicationId) {
    return _guard(() async {
      final directory = await Directory.systemTemp.createTemp(
        'switch-launcher-artwork',
      );
      try {
        final uri = await _helper.artwork(
          host,
          applicationId,
          '${directory.path}/$applicationId.img',
        );
        if (uri == null) return null;
        final file = File(uri.toFilePath());
        if (!await file.exists()) return null;
        return MoonlightArtwork(await file.readAsBytes());
      } finally {
        try {
          await directory.delete(recursive: true);
        } on FileSystemException {
          // Best effort: a leftover temporary file must not fail a tile.
        }
      }
    });
  }

  @override
  Future<void> pair(String host, {String? pin}) async {
    // Pairing goes through the helper (libgamestream keeps the certificate);
    // the CLI cannot confirm a pair on its own.
    if (pin == null) {
      throw const MoonlightException('A pairing PIN is required');
    }
    await _guard(() => _helper.pair(host, pin));
  }

  /// Helper failures speak the helper protocol; callers only know the
  /// contract's [MoonlightException].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on MoonlightHelperException catch (error) {
      throw MoonlightException(error.message, exitCode: error.exitCode);
    }
  }

  @override
  MoonlightLaunch streamLaunch({
    required String host,
    required String application,
    required MoonlightProfile profile,
  }) {
    final command = MoonlightCommand.stream(
      host: host,
      application: application,
      profile: profile,
    );
    return MoonlightLaunch(
      executable: _client.executable,
      arguments: command.processArguments,
    );
  }
}
