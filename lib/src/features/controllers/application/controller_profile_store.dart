// Shared store for global and per-game controller profiles:
// `$XDG_STATE_HOME/switch-launcher/controller_profiles.json`.

import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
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
    : _store = FileJsonStateStore(
        fileName: 'controller_profiles.json',
        path: path,
        environment: environment,
        fallback: ControllerProfiles.empty,
        decode: ControllerProfiles.fromJson,
        encode: (profiles) => profiles.toJson(),
      );

  final FileJsonStateStore<ControllerProfiles> _store;

  String get path => _store.path;

  @override
  Future<ControllerProfiles> read() => _store.read();

  /// Atomic: written beside, then renamed over.
  @override
  Future<void> write(ControllerProfiles profiles) => _store.write(profiles);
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
