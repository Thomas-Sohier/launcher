// Contract for reading recent launcher log entries.
//
// UI and notifiers depend only on [LogReaderPort], never on file paths or
// `dart:io`. Platform selection happens in `providers/diagnostics_providers.dart`.

import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';

/// Reading the launcher log failed (e.g. permission denied).
class LogReadException implements Exception {
  const LogReadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads recent structured entries from the launcher's log destination.
abstract interface class LogReaderPort {
  /// Whether log reading is supported on this platform.
  bool get isSupported;

  /// Returns up to [maxEntries] most recent log entries, newest first.
  ///
  /// A missing log file resolves to an empty list rather than throwing.
  /// Throws [LogReadException] if the log exists but cannot be read.
  Future<List<LogEntry>> readRecent({int maxEntries = 500});
}

/// Fallback for platforms or tests without a file log reader.
class UnsupportedLogReader implements LogReaderPort {
  const UnsupportedLogReader();

  @override
  bool get isSupported => false;

  @override
  Future<List<LogEntry>> readRecent({int maxEntries = 500}) async => const [];
}
