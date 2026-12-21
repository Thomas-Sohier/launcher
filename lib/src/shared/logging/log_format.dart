// Format d'une ligne de journal :
// `2026-12-21T10:15:03.042 INFO  [lifecycle] message` suivie, le cas échéant,
// de `  error: …` et de la pile (indentée).

import 'package:logging/logging.dart';

String formatLogRecord(LogRecord r) {
  final t = r.time;
  String two(int v) => v.toString().padLeft(2, '0');
  final ts =
      '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}T'
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
      '${t.millisecond.toString().padLeft(3, '0')}';
  final buf = StringBuffer('$ts ${_label(r.level)} [${r.loggerName}] ')
    ..write(r.message);
  if (r.error != null) buf.write('\n  error: ${r.error}');
  if (r.stackTrace != null) {
    final stack = r.stackTrace.toString().trimRight().split('\n');
    buf.write('\n  ${stack.join('\n  ')}');
  }
  return buf.toString();
}

String _label(Level level) => switch (level) {
  Level.SEVERE || Level.SHOUT => 'ERROR',
  Level.WARNING => 'WARN ',
  Level.INFO => 'INFO ',
  _ => 'DEBUG',
};
