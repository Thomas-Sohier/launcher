// Asynchronous tail reader for the launcher's rotating log file.
//
// Reads at most [maxBytes] from the tail of the current log file (never loading
// an unbounded file into memory and never performing synchronous I/O on the UI
// isolate). When fewer than [maxEntries] entries are found and `<path>.1`
// exists, supplements from the tail of the rotated file within the remaining
// byte budget.

import 'dart:convert';
import 'dart:io';

import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';

class FileLogReader implements LogReaderPort {
  FileLogReader({required String logPath, this.maxBytes = defaultMaxBytes})
    : _logPath = logPath;

  /// Default maximum bytes read from the tail of the log files (256 KiB).
  static const int defaultMaxBytes = 256 * 1024;

  final String _logPath;
  final int maxBytes;

  @override
  bool get isSupported => true;

  @override
  Future<List<LogEntry>> readRecent({int maxEntries = 500}) async {
    if (maxEntries <= 0 || maxBytes <= 0) return const [];

    final current = await _readTail(File(_logPath), maxBytes);
    var combined = current.entries;

    if (combined.length < maxEntries) {
      final remainingBytes = maxBytes - current.bytesRead;
      if (remainingBytes > 0) {
        final rotated = await _readTail(File('$_logPath.1'), remainingBytes);
        if (rotated.entries.isNotEmpty) {
          combined = [...rotated.entries, ...combined];
        }
      }
    }

    if (combined.length > maxEntries) {
      combined = combined.sublist(combined.length - maxEntries);
    }

    return List<LogEntry>.unmodifiable(combined.reversed);
  }

  Future<({List<LogEntry> entries, int bytesRead})> _readTail(
    File file,
    int byteBudget,
  ) async {
    try {
      if (!await file.exists()) {
        return (entries: const <LogEntry>[], bytesRead: 0);
      }
      final raf = await file.open();
      try {
        final length = await raf.length();
        if (length == 0) {
          return (entries: const <LogEntry>[], bytesRead: 0);
        }
        final truncated = length > byteBudget;
        final toRead = truncated ? byteBudget : length;
        final start = length - toRead;
        if (start > 0) {
          await raf.setPosition(start);
        }
        final bytes = await raf.read(toRead);
        var text = utf8.decode(bytes, allowMalformed: true);
        if (truncated) {
          // Drop the leading partial line cut mid-record by tail seeking.
          final newline = text.indexOf('\n');
          if (newline < 0) {
            return (entries: const <LogEntry>[], bytesRead: bytes.length);
          }
          text = text.substring(newline + 1);
        }
        return (entries: LogEntry.parseLogText(text), bytesRead: bytes.length);
      } finally {
        await raf.close();
      }
    } on FileSystemException catch (e) {
      throw LogReadException(e.osError?.message ?? e.message);
    }
  }
}
