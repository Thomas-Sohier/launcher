// Shared store for global and per-game controller profiles:
// `$XDG_STATE_HOME/switch-launcher/controller_profiles.json`.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// A missing or damaged file means [ControllerProfiles.empty].
abstract interface class ControllerProfileStore {
  /// Can be replaced by an in-memory store in tests.
  static ControllerProfileStore Function() createDefault =
      FileControllerProfileStore.new;

  Future<ControllerProfiles> read();

  /// Throws [StoreException].
  Future<void> write(ControllerProfiles profiles);
}

class FileControllerProfileStore implements ControllerProfileStore {
  FileControllerProfileStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  static String _defaultPath(Map<String, String> env) =>
      p.join(launcherStateRoot(env), 'controller_profiles.json');

  @override
  Future<ControllerProfiles> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      return ControllerProfiles.fromJson(raw);
    } on FileSystemException {
      return ControllerProfiles.empty;
    } on FormatException {
      return ControllerProfiles.empty;
    }
  }

  /// Atomic: written beside, then renamed over.
  @override
  Future<void> write(ControllerProfiles profiles) async {
    try {
      await atomicWriteString(path, jsonEncode(profiles.toJson()));
    } on FileSystemException catch (e) {
      throw StoreException('$path: $e');
    }
  }
}

class MemoryControllerProfileStore implements ControllerProfileStore {
  MemoryControllerProfileStore([this.profiles = ControllerProfiles.empty]);

  ControllerProfiles profiles;

  @override
  Future<ControllerProfiles> read() async => profiles;

  @override
  Future<void> write(ControllerProfiles profiles) async =>
      this.profiles = profiles;
}
