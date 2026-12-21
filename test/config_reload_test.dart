// Live reload of config.toml edited outside the launcher (editor, `sed -i`
// over SSH): the change is picked up, the launcher's own saves are not taken
// for outside edits, and a broken file leaves the running config in place.

import 'dart:async';
import 'dart:io';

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

void main() {
  late Directory dir;
  late File file;
  late StreamController<FileSystemEvent> events;
  late ProviderContainer container;
  final original = ConfigLoader.watchDirectory;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('config_reload');
    file = File('${dir.path}/config.toml');
    await file.writeAsString(_config);
    events = StreamController<FileSystemEvent>.broadcast();
    ConfigLoader.watchDirectory = (_) => events.stream;
    container = ProviderContainer(
      overrides: [
        configLoaderProvider.overrideWithValue(
          ConfigLoader(explicitPath: file.path),
        ),
      ],
    );
    // The shell keeps the toast layer listened to, as the UI does.
    container.listen(toastProvider, (_, _) {});
    await container.read(configProvider.future);
  });

  tearDown(() async {
    container.dispose();
    ConfigLoader.watchDirectory = original;
    await events.close();
    await dir.delete(recursive: true);
  });

  /// What `sed -i` does: a temporary file renamed over config.toml.
  void touched() =>
      events.add(FileSystemMoveEvent('${dir.path}/sedXYZ', false, file.path));

  Future<void> settled() async {
    await Future<void>.delayed(
      ConfigNotifier.reloadDebounce + const Duration(milliseconds: 100),
    );
  }

  List<String>? argsOf(String id) =>
      container.read(configProvider).value?.entryById(id)?.args;

  test('an outside edit is reloaded and announced', () async {
    await file.writeAsString(
      _config.replaceFirst(
        'exec = "/opt/game"',
        'exec = "/opt/game"\nargs = ["--play"]',
      ),
    );
    touched();
    await settled();

    expect(argsOf('game'), ['--play']);
    expect(container.read(toastProvider)?.message, 'Configuration reloaded');
    expect(container.read(toastProvider)?.isError, isFalse);
  });

  test('a burst of events reloads once', () async {
    await file.writeAsString(_config.replaceFirst('Kiosk', 'Thomas'));
    for (var i = 0; i < 5; i++) {
      touched();
    }
    await settled();
    expect(container.read(configProvider).value?.settings.userName, 'Thomas');
  });

  test('the launcher\'s own save is not taken for an outside edit', () async {
    final notifier = container.read(configProvider.notifier);
    final current = container.read(configProvider).value!;
    await notifier.saveSettings(current.settings.copyWith(userName: 'Saved'));
    touched();
    await settled();

    expect(container.read(toastProvider), isNull);
    expect(container.read(configProvider).value?.settings.userName, 'Saved');
  });

  test('an unrelated file in the folder is ignored', () async {
    await file.writeAsString(_config.replaceFirst('Kiosk', 'Other'));
    events.add(
      FileSystemModifyEvent('${dir.path}/moonlight.toml', false, true),
    );
    await settled();
    expect(container.read(configProvider).value?.settings.userName, 'Kiosk');
  });

  test('a broken file keeps the running config and says so once', () async {
    await file.writeAsString('[settings\nuser_name = ');
    touched();
    await settled();

    expect(container.read(configProvider).value?.settings.userName, 'Kiosk');
    final toast = container.read(toastProvider);
    expect(toast?.isError, isTrue);
    expect(toast?.message, startsWith('Configuration not reloaded:'));

    // The same broken text is not reported again.
    container.read(toastProvider.notifier).clear();
    touched();
    await settled();
    expect(container.read(toastProvider), isNull);

    // Fixing it reloads.
    await file.writeAsString(_config.replaceFirst('Kiosk', 'Fixed'));
    touched();
    await settled();
    expect(container.read(configProvider).value?.settings.userName, 'Fixed');
  });
}
