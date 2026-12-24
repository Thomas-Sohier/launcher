// Persistent store for the player's brightness and volume levels:
// `$XDG_STATE_HOME/switch-launcher/quick_levels.json`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Saved brightness and volume fractions (`0..1`), null when never chosen.
@immutable
class QuickLevels {
  const QuickLevels({this.brightness, this.volume});

  static const empty = QuickLevels();

  final double? brightness;
  final double? volume;

  bool get isEmpty => brightness == null && volume == null;

  QuickLevels copyWith({double? brightness, double? volume}) => QuickLevels(
    brightness: brightness ?? this.brightness,
    volume: volume ?? this.volume,
  );

  @override
  bool operator ==(Object other) =>
      other is QuickLevels &&
      other.brightness == brightness &&
      other.volume == volume;

  @override
  int get hashCode => Object.hash(brightness, volume);
}

/// A missing or damaged file means no saved levels.
abstract interface class QuickLevelsStore {
  /// Replaced by an in-memory store in `test/flutter_test_config.dart`.
  static QuickLevelsStore Function() createDefault = FileQuickLevelsStore.new;

  Future<QuickLevels> read();

  /// Throws [StoreException].
  Future<void> write(QuickLevels levels);
}

class FileQuickLevelsStore implements QuickLevelsStore {
  FileQuickLevelsStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  static String _defaultPath(Map<String, String> env) =>
      p.join(launcherStateRoot(env), 'quick_levels.json');

  static double? _level(Object? raw) {
    if (raw is! num || !raw.isFinite) return null;
    return raw.toDouble().clamp(0.0, 1.0);
  }

  @override
  Future<QuickLevels> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      if (raw is! Map) {
        Log.quickMenu.warning('quick levels unreadable ($path): not an object');
        return QuickLevels.empty;
      }
      return QuickLevels(
        brightness: _level(raw['brightness']),
        volume: _level(raw['volume']),
      );
    } on FileSystemException {
      return QuickLevels.empty;
    } on FormatException catch (e) {
      Log.quickMenu.warning('quick levels unreadable ($path)', e);
      return QuickLevels.empty;
    }
  }

  /// Atomic: written beside, then renamed over.
  @override
  Future<void> write(QuickLevels levels) async {
    try {
      await atomicWriteString(
        path,
        jsonEncode({
          'version': 1,
          if (levels.brightness case final b?) 'brightness': b,
          if (levels.volume case final v?) 'volume': v,
        }),
      );
    } on FileSystemException catch (e) {
      throw StoreException('$path: $e');
    }
  }
}

class MemoryQuickLevelsStore implements QuickLevelsStore {
  MemoryQuickLevelsStore([this.levels = QuickLevels.empty]);

  QuickLevels levels;

  @override
  Future<QuickLevels> read() async => levels;

  @override
  Future<void> write(QuickLevels levels) async => this.levels = levels;
}
