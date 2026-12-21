import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:switch_launcher/src/shared/logging/launcher_logging.dart';

final class _MemorySink implements LogSink {
  final lines = <String>[];

  @override
  void write(String line) => lines.add(line);

  @override
  Future<void> close() async {}
}

void main() {
  late LauncherLogging? installed;

  setUp(() => installed = null);
  tearDown(() async {
    await installed?.dispose();
    Logger.root.level = Level.INFO;
  });

  group('format', () {
    test('timestamp to the millisecond, level, domain and message', () {
      final record = LogRecord(Level.WARNING, 'no window', 'lifecycle');
      final line = formatLogRecord(record);
      expect(
        line,
        matches(
          RegExp(
            r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3} WARN  \[lifecycle\] no window$',
          ),
        ),
      );
    });

    test('error and stack follow on indented lines', () {
      final record = LogRecord(
        Level.SEVERE,
        'boom',
        'process',
        StateError('bad'),
        StackTrace.fromString('#0 f (a.dart:1)\n#1 g (b.dart:2)'),
      );
      final lines = formatLogRecord(record).split('\n');
      expect(lines[0], contains('ERROR [process] boom'));
      expect(lines[1], '  error: Bad state: bad');
      expect(lines[2], '  #0 f (a.dart:1)');
      expect(lines[3], '  #1 g (b.dart:2)');
    });
  });

  group('level', () {
    test('parses the names, null otherwise', () {
      expect(parseLogLevel('debug'), Level.FINE);
      expect(parseLogLevel(' INFO '), Level.INFO);
      expect(parseLogLevel('warning'), Level.WARNING);
      expect(parseLogLevel('error'), Level.SEVERE);
      expect(parseLogLevel('chatty'), isNull);
      expect(parseLogLevel(null), isNull);
    });

    test('SWITCH_LAUNCHER_LOG filters, the default applies without it', () {
      final sink = _MemorySink();
      installed = LauncherLogging.install(
        environment: {logLevelEnvVar: 'warning'},
        sinks: [sink],
      );
      Log.lifecycle
        ..fine('hidden debug')
        ..info('hidden info')
        ..warning('shown');
      expect(sink.lines, hasLength(1));
      expect(sink.lines.single, contains('[lifecycle] shown'));

      final other = _MemorySink();
      installed = LauncherLogging.install(
        environment: const {},
        sinks: [other],
      );
      Log.guide
        ..fine('hidden debug')
        ..info('shown info');
      expect(other.lines.single, contains('[guide] shown info'));

      final debug = _MemorySink();
      installed = LauncherLogging.install(
        environment: {logLevelEnvVar: 'debug'},
        sinks: [debug],
      );
      Log.perf.fine('now visible');
      expect(debug.lines.single, contains('[perf] now visible'));
    });

    test('an unknown value falls back to the default level', () {
      final sink = _MemorySink();
      installed = LauncherLogging.install(
        environment: {logLevelEnvVar: 'nope'},
        sinks: [sink],
        defaultLevel: Level.WARNING,
      );
      Log.sway
        ..info('hidden')
        ..warning('shown');
      expect(sink.lines, hasLength(1));
    });
  });

  group('file sink', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('launcher_log_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('creates the folder and appends lines', () {
      final path = '${dir.path}/nested/launcher.log';
      RotatingFileLogSink(path: path)
        ..write('one')
        ..write('two');
      expect(File(path).readAsStringSync(), 'one\ntwo\n');
    });

    test('rotates to .1 past the maximum size, keeping a single backup', () {
      final path = '${dir.path}/launcher.log';
      final sink = RotatingFileLogSink(path: path, maxBytes: 20);
      for (var i = 0; i < 12; i++) {
        sink.write('line-number-$i'); // 14 bytes with the newline
      }
      final current = File(path).readAsStringSync();
      final backup = File('$path.1').readAsStringSync();
      expect(current.length, lessThanOrEqualTo(20));
      expect(backup.length, lessThanOrEqualTo(20));
      expect(current, contains('line-number-11'));
      expect(File('$path.2').existsSync(), isFalse);
    });

    test('a new sink continues after the existing size', () {
      final path = '${dir.path}/launcher.log';
      RotatingFileLogSink(path: path, maxBytes: 30).write('abcdefghijklmnop');
      RotatingFileLogSink(path: path, maxBytes: 30).write('abcdefghijklmnop');
      expect(File('$path.1').readAsStringSync(), 'abcdefghijklmnop\n');
      expect(File(path).readAsStringSync(), 'abcdefghijklmnop\n');
    });

    test('an unwritable path disables the sink without throwing', () {
      final blocker = File('${dir.path}/file')..writeAsStringSync('x');
      final sink = RotatingFileLogSink(
        path: '${blocker.path}/sub/launcher.log',
      );
      expect(() => sink.write('a'), returnsNormally);
      expect(() => sink.write('b'), returnsNormally);
    });

    test('install writes formatted records to the file', () {
      final path = '${dir.path}/launcher.log';
      installed = LauncherLogging.install(
        environment: const {},
        sinks: [RotatingFileLogSink(path: path)],
      );
      Log.config.info('config loaded: /x/config.toml');
      expect(
        File(path).readAsStringSync(),
        contains('INFO  [config] config loaded: /x/config.toml'),
      );
    });
  });

  group('default path', () {
    test('XDG_STATE_HOME first, then ~/.local/state', () {
      expect(
        defaultLogFilePath({'XDG_STATE_HOME': '/s', 'HOME': '/h'}),
        '/s/switch-launcher/launcher.log',
      );
      expect(
        defaultLogFilePath({'HOME': '/h'}),
        '/h/.local/state/switch-launcher/launcher.log',
      );
      expect(
        defaultLogFilePath({'XDG_STATE_HOME': '', 'HOME': '/h'}),
        '/h/.local/state/switch-launcher/launcher.log',
      );
    });
  });
}
