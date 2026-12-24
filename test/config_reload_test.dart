// Live reload of config.toml edited outside the launcher (editor, `sed -i`
// over SSH): the change is picked up, the launcher's own saves are not taken
// for outside edits, and a broken file leaves the running config in place.

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

const _config = '''
[settings]
user_name = "Kiosk"
language = "en"

[[menu]]
name = "Apps"

[[menu.entry]]
id = "game"
title = "Game"
exec = "/opt/game"
''';

/// The disk in memory: real file I/O never completes in virtual time.
class _MemoryLoader extends ConfigLoader {
  _MemoryLoader() : super(explicitPath: '/kiosk/config.toml');

  String text = _config;

  @override
  Future<String?> readText(File file) async => text;

  @override
  Future<void> writeText(File target, String content) async => text = content;

  @override
  Future<bool> seedIfMissing(String content) async => false;
}

void main() {
  late StreamController<FileSystemEvent> events;
  late _MemoryLoader loader;
  late ProviderContainer container;
  late FakeAsync time;
  final original = ConfigLoader.watchDirectory;

  tearDown(() => ConfigLoader.watchDirectory = original);

  /// [body] in virtual time, on a launcher that has loaded its config.
  void reloadTest(String description, void Function() body) {
    test(description, () {
      fakeAsync((async) {
        time = async;
        events = StreamController<FileSystemEvent>.broadcast();
        ConfigLoader.watchDirectory = (_) => events.stream;
        loader = _MemoryLoader();
        container = ProviderContainer(
          overrides: [configLoaderProvider.overrideWithValue(loader)],
        );
        // The shell keeps the toast layer listened to, as the UI does.
        container.listen(toastProvider, (_, _) {});
        container.listen(configProvider, (_, _) {});
        async.flushMicrotasks();
        expect(container.read(configProvider).hasValue, isTrue);
        body();
        container.dispose();
        unawaited(events.close());
        async.flushMicrotasks();
      });
    });
  }

  /// What `sed -i` does: a temporary file renamed over config.toml.
  void touched() => events.add(
    FileSystemMoveEvent('/kiosk/sedXYZ', false, '/kiosk/config.toml'),
  );

  void settled() => time.elapse(
    ConfigNotifier.reloadDebounce + const Duration(milliseconds: 100),
  );

  List<String>? argsOf(String id) =>
      container.read(configProvider).value?.entryById(id)?.args;

  reloadTest('an outside edit is reloaded and announced', () {
    loader.text = _config.replaceFirst(
      'exec = "/opt/game"',
      'exec = "/opt/game"\nargs = ["--play"]',
    );
    touched();
    settled();

    expect(argsOf('game'), ['--play']);
    expect(container.read(toastProvider)?.message, 'Configuration reloaded');
    expect(container.read(toastProvider)?.isError, isFalse);
  });

  reloadTest('a burst of events reloads once', () {
    loader.text = _config.replaceFirst('Kiosk', 'Thomas');
    for (var i = 0; i < 5; i++) {
      touched();
    }
    settled();
    expect(container.read(configProvider).value?.settings.user.name, 'Thomas');
  });

  reloadTest('the launcher\'s own save is not taken for an outside edit', () {
    final notifier = container.read(configProvider.notifier);
    final current = container.read(configProvider).value!;
    unawaited(
      notifier.saveSettings(
        current.settings.copyWith(
          user: current.settings.user.copyWith(name: 'Saved'),
        ),
      ),
    );
    time.flushMicrotasks();
    expect(loader.text, contains('Saved'));
    touched();
    settled();

    expect(container.read(toastProvider), isNull);
    expect(container.read(configProvider).value?.settings.user.name, 'Saved');
  });

  reloadTest('an unrelated file in the folder is ignored', () {
    loader.text = _config.replaceFirst('Kiosk', 'Other');
    events.add(FileSystemModifyEvent('/kiosk/moonlight.toml', false, true));
    settled();
    expect(container.read(configProvider).value?.settings.user.name, 'Kiosk');
  });

  reloadTest('a broken file keeps the running config and says so once', () {
    loader.text = '[settings\nuser_name = ';
    touched();
    settled();

    expect(container.read(configProvider).value?.settings.user.name, 'Kiosk');
    final toast = container.read(toastProvider);
    expect(toast?.isError, isTrue);
    expect(toast?.message, startsWith('Configuration not reloaded:'));

    // The same broken text is not reported again.
    container.read(toastProvider.notifier).clear();
    touched();
    settled();
    expect(container.read(toastProvider), isNull);

    // Fixing it reloads.
    loader.text = _config.replaceFirst('Kiosk', 'Fixed');
    touched();
    settled();
    expect(container.read(configProvider).value?.settings.user.name, 'Fixed');
  });
}
