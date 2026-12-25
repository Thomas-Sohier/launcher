// Generic JSON state file under `$XDG_STATE_HOME/switch-launcher/<fileName>`.
// Missing or damaged files fall back to an empty value so state corruption
// never keeps the launcher from starting.

import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Reads and atomically writes a JSON state value [T] at [path].
///
/// Missing files (`FileSystemException`) and invalid JSON (`FormatException`)
/// return [fallback]. Write failures throw [StoreException].
class FileJsonStateStore<T> {
  FileJsonStateStore({
    required String fileName,
    required this.fallback,
    required T Function(Object? json) decode,
    required Object? Function(T value) encode,
    String? path,
    Map<String, String>? environment,
    Logger? logger,
    String? label,
  }) : path =
           path ?? defaultPath(fileName, environment ?? Platform.environment),
       _decode = decode,
       _encode = encode,
       _logger = logger,
       _label = label;

  /// Resolves `$XDG_STATE_HOME/switch-launcher/<fileName>` for [environment].
  static String defaultPath(
    String fileName, [
    Map<String, String>? environment,
  ]) =>
      p.join(launcherStateRoot(environment ?? Platform.environment), fileName);

  final String path;
  final T fallback;
  final T Function(Object? json) _decode;
  final Object? Function(T value) _encode;
  final Logger? _logger;
  final String? _label;

  Future<T> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      return _decode(raw);
    } on FileSystemException {
      return fallback;
    } on FormatException catch (e) {
      if (_logger case final log?) {
        log.warning('${_label ?? 'state'} unreadable ($path)', e);
      }
      return fallback;
    }
  }

  /// Atomic: written beside, then renamed over.
  Future<void> write(T value) async {
    try {
      await atomicWriteString(path, jsonEncode(_encode(value)));
    } on FileSystemException catch (e) {
      throw StoreException('$path: $e');
    }
  }
}

/// In-memory counterpart to [FileJsonStateStore] for tests and fallbacks.
class MemoryJsonStateStore<T> {
  MemoryJsonStateStore(this.value);

  T value;

  Future<T> read() async => value;

  Future<void> write(T value) async => this.value = value;
}
