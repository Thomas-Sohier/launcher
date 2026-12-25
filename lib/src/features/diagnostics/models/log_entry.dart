// Structured representation of launcher log entries parsed from the format
// emitted by `lib/src/shared/logging/log_format.dart`.

import 'package:flutter/foundation.dart';

/// Severity of a parsed log record.
enum LogLevel { debug, info, warning, error }

/// Severity filter for the log viewer.
enum LogLevelFilter {
  all,
  debug,
  info,
  warning,
  error;

  /// Whether [level] passes this filter.
  bool matches(LogLevel level) => switch (this) {
    LogLevelFilter.all => true,
    LogLevelFilter.debug => level == LogLevel.debug,
    LogLevelFilter.info => level == LogLevel.info,
    LogLevelFilter.warning => level == LogLevel.warning,
    LogLevelFilter.error => level == LogLevel.error,
  };
}

/// One structured entry from the launcher log file.
@immutable
class LogEntry {
  const LogEntry({
    required this.timestamp,
    required this.level,
    required this.domain,
    required this.message,
    this.detail,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String domain;
  final String message;

  /// Optional indented continuation lines (`error: …` and stack trace).
  final String? detail;

  /// Compact `HH:mm:ss.SSS` representation for list rows.
  String get timeLabel {
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = timestamp.millisecond.toString().padLeft(3, '0');
    return '${two(timestamp.hour)}:${two(timestamp.minute)}:${two(timestamp.second)}.$ms';
  }

  /// Header emitted by `formatLogRecord`:
  /// `2026-12-21T10:15:03.042 INFO  [lifecycle] message`
  static final RegExp _headerPattern = RegExp(
    r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3})\s+(ERROR|WARN|INFO|DEBUG)\s+\[([^\]]+)\]\s?(.*)$',
  );

  /// Parses raw log text formatted by `log_format.dart` into entries.
  ///
  /// Indented continuation lines (`  error: …`, stack frames) are grouped into
  /// the preceding entry's [detail]. Orphaned lines before the first valid
  /// header (for instance after tail-byte truncation) are ignored.
  static List<LogEntry> parseLogText(String content) {
    if (content.isEmpty) return const [];
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    final entries = <LogEntry>[];

    DateTime? timestamp;
    LogLevel? level;
    String? domain;
    String? message;
    final detailLines = <String>[];

    void flush() {
      if (timestamp == null ||
          level == null ||
          domain == null ||
          message == null) {
        return;
      }
      // Trim trailing blank continuation lines while preserving interior ones.
      while (detailLines.isNotEmpty && detailLines.last.isEmpty) {
        detailLines.removeLast();
      }
      entries.add(
        LogEntry(
          timestamp: timestamp,
          level: level,
          domain: domain,
          message: message,
          detail: detailLines.isEmpty ? null : detailLines.join('\n'),
        ),
      );
      detailLines.clear();
    }

    for (final line in lines) {
      final match = _headerPattern.firstMatch(line);
      if (match != null) {
        final parsedTime = DateTime.tryParse(match.group(1)!);
        if (parsedTime != null) {
          flush();
          timestamp = parsedTime;
          level = _parseLevel(match.group(2)!);
          domain = match.group(3)!;
          message = match.group(4)!;
          continue;
        }
      }
      if (timestamp == null) {
        // Leading fragment before the first valid header: skip safely.
        continue;
      }
      if (line.startsWith('  ')) {
        detailLines.add(line.substring(2));
      } else if (line.startsWith('\t')) {
        detailLines.add(line.substring(1));
      } else if (line.isNotEmpty) {
        detailLines.add(line);
      } else if (detailLines.isNotEmpty) {
        detailLines.add('');
      }
    }
    flush();
    return List<LogEntry>.unmodifiable(entries);
  }

  static LogLevel _parseLevel(String raw) => switch (raw) {
    'ERROR' => LogLevel.error,
    'WARN' => LogLevel.warning,
    'INFO' => LogLevel.info,
    _ => LogLevel.debug,
  };

  @override
  bool operator ==(Object other) =>
      other is LogEntry &&
      timestamp == other.timestamp &&
      level == other.level &&
      domain == other.domain &&
      message == other.message &&
      detail == other.detail;

  @override
  int get hashCode => Object.hash(timestamp, level, domain, message, detail);

  @override
  String toString() =>
      'LogEntry($timeLabel ${level.name} [$domain] $message${detail == null ? '' : ' (+detail)'})';
}
