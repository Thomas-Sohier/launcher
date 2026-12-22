// Installation du journal : niveau, destinations, format. Un seul point
// d'entrée, appelé au début de `main`.
//
// Niveau : variable `SWITCH_LAUNCHER_LOG` = `debug` | `info` | `warning` |
// `error` ; à défaut [defaultLevel] (info en release).

import 'dart:async';

import 'package:logging/logging.dart';
import 'package:switch_launcher/src/shared/logging/log_format.dart';
import 'package:switch_launcher/src/shared/logging/log_sink.dart';

export 'log.dart';
export 'log_format.dart';
export 'log_sink.dart';

/// Variable d'environnement qui règle le niveau.
const logLevelEnvVar = 'SWITCH_LAUNCHER_LOG';

/// Niveau demandé par [value] (`debug`, `info`, `warning`, `error`), ou
/// `null` s'il est absent ou inconnu.
Level? parseLogLevel(String? value) => switch (value?.trim().toLowerCase()) {
  'debug' || 'fine' || 'all' => Level.FINE,
  'info' => Level.INFO,
  'warning' || 'warn' => Level.WARNING,
  'error' || 'severe' => Level.SEVERE,
  _ => null,
};

final class LauncherLogging {
  LauncherLogging._(this._subscription, this.sinks);

  final StreamSubscription<LogRecord> _subscription;
  final List<LogSink> sinks;

  /// Branche [sinks] sur la racine des loggers. Sans [sinks], stderr + fichier
  /// d'après [environment]. Réinstaller remplace l'installation précédente.
  static LauncherLogging install({
    required Map<String, String> environment,
    List<LogSink>? sinks,
    Level defaultLevel = Level.INFO,
  }) {
    _current?.dispose();
    Logger.root.level =
        parseLogLevel(environment[logLevelEnvVar]) ?? defaultLevel;
    final active =
        sinks ??
        [
          const StderrLogSink(),
          RotatingFileLogSink(path: defaultLogFilePath(environment)),
        ];
    return _current = LauncherLogging._(
      Logger.root.onRecord.listen((record) {
        final line = formatLogRecord(record);
        for (final sink in active) {
          sink.write(line);
        }
      }),
      active,
    );
  }

  static LauncherLogging? _current;

  /// Un isolate secondaire n'hérite pas des listeners : il écrit sur stderr
  /// seulement (pas de fichier partagé entre isolates).
  static void attachStderrInIsolate({Level level = Level.INFO}) {
    Logger.root.level = level;
    Logger.root.onRecord.listen(
      (record) => const StderrLogSink().write(formatLogRecord(record)),
    );
  }

  Future<void> dispose() async {
    await _subscription.cancel();
    for (final sink in sinks) {
      await sink.close();
    }
    if (identical(_current, this)) _current = null;
  }
}
