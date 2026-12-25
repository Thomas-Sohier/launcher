import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/diagnostics/application/file_log_reader.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/log_viewer_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/logging/log_format.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeLogReader implements LogReaderPort {
  _FakeLogReader({this.entries = const []});

  List<LogEntry> entries;
  Exception? error;
  int readCount = 0;

  @override
  bool get isSupported => true;

  @override
  Future<List<LogEntry>> readRecent({int maxEntries = 500}) async {
    readCount++;
    if (error != null) throw error!;
    return entries.take(maxEntries).toList(growable: false);
  }
}

void main() {
  group('LogEntry.parseLogText', () {
    test('parses records emitted by formatLogRecord with detail blocks', () {
      final records = [
        LogRecord(Level.FINE, 'probe started', 'input'),
        LogRecord(Level.INFO, 'app launched', 'lifecycle'),
        LogRecord(Level.WARNING, 'slow frame', 'frames'),
        LogRecord(
          Level.SEVERE,
          'crash detected',
          'app',
          StateError('boom'),
          StackTrace.fromString('#0 main (main.dart:10)\n#1 run (app.dart:20)'),
        ),
      ];
      final text = records.map(formatLogRecord).join('\n');

      final parsed = LogEntry.parseLogText(text);
      expect(parsed, hasLength(4));
      expect(parsed[0].level, LogLevel.debug);
      expect(parsed[0].domain, 'input');
      expect(parsed[0].message, 'probe started');
      expect(parsed[0].detail, isNull);

      expect(parsed[1].level, LogLevel.info);
      expect(parsed[1].domain, 'lifecycle');
      expect(parsed[1].message, 'app launched');

      expect(parsed[2].level, LogLevel.warning);
      expect(parsed[2].domain, 'frames');
      expect(parsed[2].message, 'slow frame');

      expect(parsed[3].level, LogLevel.error);
      expect(parsed[3].domain, 'app');
      expect(parsed[3].message, 'crash detected');
      expect(parsed[3].detail, contains('error: Bad state: boom'));
      expect(parsed[3].detail, contains('#0 main (main.dart:10)'));
      expect(parsed[3].detail, contains('#1 run (app.dart:20)'));
    });

    test('skips orphaned leading lines before the first valid header', () {
      const text =
          'truncated partial line\n'
          '  orphaned stack line\n'
          '2026-12-25T10:15:03.042 INFO  [config] loaded\n';
      final parsed = LogEntry.parseLogText(text);
      expect(parsed, hasLength(1));
      expect(parsed.single.domain, 'config');
      expect(parsed.single.message, 'loaded');
      expect(parsed.single.timeLabel, '10:15:03.042');
    });

    test('LogLevelFilter.matches filters each severity accurately', () {
      expect(LogLevelFilter.all.matches(LogLevel.debug), isTrue);
      expect(LogLevelFilter.all.matches(LogLevel.error), isTrue);
      expect(LogLevelFilter.debug.matches(LogLevel.debug), isTrue);
      expect(LogLevelFilter.debug.matches(LogLevel.info), isFalse);
      expect(LogLevelFilter.info.matches(LogLevel.info), isTrue);
      expect(LogLevelFilter.warning.matches(LogLevel.warning), isTrue);
      expect(LogLevelFilter.warning.matches(LogLevel.error), isFalse);
      expect(LogLevelFilter.error.matches(LogLevel.error), isTrue);
    });
  });

  group('FileLogReader', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('log_reader_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('returns empty list when log file does not exist', () async {
      final reader = FileLogReader(
        logPath: p.join(tempDir.path, 'missing.log'),
      );
      expect(reader.isSupported, isTrue);
      expect(await reader.readRecent(), isEmpty);
    });

    test(
      'supplements current log with rotated .1 file up to maxEntries',
      () async {
        final logPath = p.join(tempDir.path, 'launcher.log');
        await File('$logPath.1').writeAsString(
          '2026-12-25T09:00:01.000 INFO  [app] one\n'
          '2026-12-25T09:00:02.000 INFO  [app] two\n'
          '2026-12-25T09:00:03.000 WARN  [input] three\n',
        );
        await File(logPath).writeAsString(
          '2026-12-25T10:00:01.000 INFO  [lifecycle] four\n'
          '2026-12-25T10:00:02.000 ERROR [lifecycle] five\n'
          '  error: failed\n',
        );

        final reader = FileLogReader(logPath: logPath);
        final entries = await reader.readRecent(maxEntries: 4);

        // Newest first, combining current and rotated .1 up to 4 entries.
        expect(entries.map((e) => e.message).toList(), [
          'five',
          'four',
          'three',
          'two',
        ]);
        expect(entries.first.detail, 'error: failed');
      },
    );

    test('bounds read bytes to maxBytes tail cleanly on large files', () async {
      final logPath = p.join(tempDir.path, 'launcher.log');
      final buf = StringBuffer();
      for (var i = 0; i < 200; i++) {
        final sec = (i % 60).toString().padLeft(2, '0');
        final min = (i ~/ 60).toString().padLeft(2, '0');
        buf.writeln('2026-12-25T10:$min:$sec.000 INFO  [app] entry-$i-éàü');
      }
      await File(logPath).writeAsString(buf.toString());

      final reader = FileLogReader(logPath: logPath, maxBytes: 512);
      final entries = await reader.readRecent();

      expect(entries, isNotEmpty);
      expect(entries.length, lessThan(20));
      expect(entries.first.message, 'entry-199-éàü');
    });

    test(
      'UnsupportedLogReader reports unsupported and returns empty',
      () async {
        const reader = UnsupportedLogReader();
        expect(reader.isSupported, isFalse);
        expect(await reader.readRecent(), isEmpty);
      },
    );
  });

  group('LogViewerNotifier', () {
    final sampleEntries = [
      LogEntry(
        timestamp: DateTime(2026, 12, 25, 10, 0, 3),
        level: LogLevel.error,
        domain: 'lifecycle',
        message: 'close failed',
        detail: 'error: timeout',
      ),
      LogEntry(
        timestamp: DateTime(2026, 12, 25, 10, 0, 2),
        level: LogLevel.warning,
        domain: 'input',
        message: 'device lost',
      ),
      LogEntry(
        timestamp: DateTime(2026, 12, 25, 10, 0, 1),
        level: LogLevel.info,
        domain: 'app',
        message: 'started',
      ),
    ];

    test(
      'loads entries, filters by level and domain, and moves cursor',
      () async {
        final fake = _FakeLogReader(entries: sampleEntries);
        final container = ProviderContainer(
          overrides: [logReaderPortProvider.overrideWithValue(fake)],
        );
        addTearDown(container.dispose);

        // Keep autoDispose provider alive for the test.
        final sub = container.listen(logViewerProvider, (_, _) {});
        addTearDown(sub.close);

        // Wait for initial async load to settle.
        await pumpEventQueue();

        var state = container.read(logViewerProvider);
        expect(state.loading, isFalse);
        expect(state.error, isNull);
        expect(state.entries, sampleEntries);
        expect(state.availableDomains, ['app', 'input', 'lifecycle']);
        expect(state.selectedIndex, 0);

        final notifier = container.read(logViewerProvider.notifier);
        notifier.moveSelection(2);
        expect(container.read(logViewerProvider).selectedIndex, 2);
        notifier.moveSelection(5);
        expect(container.read(logViewerProvider).selectedIndex, 2);
        notifier.pageSelection(-1);
        expect(container.read(logViewerProvider).selectedIndex, 0);

        // Cycle level backwards from `all` -> `error`.
        notifier.cycleLevel(-1);
        state = container.read(logViewerProvider);
        expect(state.levelFilter, LogLevelFilter.error);
        expect(state.filteredEntries.map((e) => e.message), ['close failed']);

        // Back to `all`, then cycle domain to `'app'`.
        notifier.cycleLevel(1);
        notifier.cycleDomain(1);
        state = container.read(logViewerProvider);
        expect(state.domainFilter, 'app');
        expect(state.filteredEntries.map((e) => e.message), ['started']);

        // Refresh error surfaces in state.error.
        fake.error = const LogReadException('permission denied');
        await notifier.refresh();
        state = container.read(logViewerProvider);
        expect(state.error, 'permission denied');
        expect(state.entries, isEmpty);
      },
    );
  });

  testWidgets('LogViewerPage renders filtered entries and detail block', (
    tester,
  ) async {
    final fixed = LogViewerState(
      load: LogLoadReady([
        LogEntry(
          timestamp: DateTime(2026, 12, 25, 10, 15, 3, 42),
          level: LogLevel.error,
          domain: 'lifecycle',
          message: 'launch failed',
          detail: 'error: exit code 1',
        ),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: LauncherTheme(accent: const Color(0xFF00E5FF)),
          strings: const AppStrings('en'),
          assetsRoot: '',
          child: LauncherStyleScope.settings(
            child: Scaffold(body: LogViewerPage(fixedState: fixed)),
          ),
        ),
      ),
    );
    expect(find.text('Logs'), findsOneWidget);
    expect(find.text('launch failed'), findsOneWidget);
    expect(find.text('error: exit code 1'), findsOneWidget);
    expect(find.text('[lifecycle]'), findsOneWidget);
  });
}
