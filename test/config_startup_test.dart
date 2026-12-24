// A config.toml that cannot be used never keeps the kiosk from starting, and
// is never lost when the launcher saves over it.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

const _entry = '[[menu.entry]]\nid = "a"\nexec = "/a"\n';

void main() {
  late Directory dir;
  late File file;
  late File kept;
  final original = ConfigLoader.watchDirectory;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('config_startup');
    file = File('${dir.path}/config.toml');
    kept = File('${file.path}.invalid');
    ConfigLoader.watchDirectory = (_) => const Stream.empty();
  });

  tearDown(() async {
    ConfigLoader.watchDirectory = original;
    await dir.delete(recursive: true);
  });

  ProviderContainer container() {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        configLoaderProvider.overrideWithValue(
          ConfigLoader(explicitPath: file.path),
        ),
        inputReadyProvider.overrideWith((ref) async {}),
        compositorBootProvider.overrideWith(
          (ref) async => const CompositorBootFailure('test'),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  for (final (name, text) in [
    ('a syntax error', '[settings\nuser_name = '),
    ('a value of the wrong type', '[settings]\nshow_clock = "yes"\n'),
    ('an entry without a command', '[[menu]]\n[[menu.entry]]\nid = "a"\n'),
    ('a duplicate id', '[[menu]]\n$_entry$_entry'),
  ]) {
    test('$name starts with the defaults and leaves the file alone', () async {
      await file.writeAsString(text);
      final c = container();
      await c.read(bootstrapProvider.future);

      final config = c.read(configProvider).requireValue;
      expect(config.settings, const Settings());
      expect(config.sections, isEmpty);
      expect(c.read(configProvider.notifier).startupError, isNotNull);
      expect(await file.readAsString(), text);
    });
  }

  test('the shell announces it', () async {
    await file.writeAsString('[settings\n');
    final input = ManualInputService();
    addTearDown(input.dispose);
    await input.start([]);
    final c = ProviderContainer(
      overrides: [
        configLoaderProvider.overrideWithValue(
          ConfigLoader(explicitPath: file.path),
        ),
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    addTearDown(c.dispose);
    await c.read(configProvider.future);
    c.read(shellControllerProvider);
    await pumpEventQueue();

    final toast = c.read(toastProvider);
    expect(toast?.isError, isTrue);
    expect(
      toast?.message,
      startsWith(
        c.read(stringsProvider).text('Invalid configuration, defaults used'),
      ),
    );
  });

  test('a save keeps the invalid file aside, once', () async {
    const broken = '[settings\nuser_name = "Mine"';
    await file.writeAsString(broken);
    final c = container();
    await c.read(configProvider.future);
    final notifier = c.read(configProvider.notifier);

    await notifier.saveSettings(
      const Settings(user: UserSettings(name: 'New')),
    );
    expect(await kept.readAsString(), broken);
    expect(await file.readAsString(), contains('New'));

    await kept.delete();
    await notifier.saveSettings(
      const Settings(user: UserSettings(name: 'Newer')),
    );
    expect(await kept.exists(), isFalse);
  });

  test('fixing the file brings the configuration back', () async {
    await file.writeAsString('[settings\n');
    final c = container();
    await c.read(configProvider.future);
    await file.writeAsString('[settings]\nuser_name = "Fixed"\n');
    await c.read(configProvider.notifier).reloadIfChanged();
    expect(c.read(configProvider).requireValue.settings.user.name, 'Fixed');
  });

  test('a disk that refuses surfaces as a StoreException', () async {
    // A file where the configuration folder should be.
    final blocked = ConfigLoader(explicitPath: '${file.path}/config.toml');
    await file.writeAsString('');
    final refused = throwsA(
      isA<StoreException>().having(
        (e) => '$e',
        'text',
        allOf(startsWith(blocked.configPath), isNot(contains('Exception'))),
      ),
    );
    final c = ProviderContainer(
      overrides: [configLoaderProvider.overrideWithValue(blocked)],
    );
    addTearDown(c.dispose);
    await c.read(configProvider.future);
    final notifier = c.read(configProvider.notifier);
    expect(notifier.startupError, isA<StoreException>());
    await expectLater(notifier.saveSettings(const Settings()), refused);
    await expectLater(notifier.saveSections((s) => s), refused);
    await expectLater(notifier.saveGuideBinding(Binding.defaultGuide), refused);
    await expectLater(notifier.reload(), refused);
  });

  test('a valid file reports nothing and is not copied', () async {
    await file.writeAsString('[settings]\nuser_name = "Ok"\n');
    final c = container();
    await c.read(configProvider.future);
    final notifier = c.read(configProvider.notifier);
    expect(notifier.startupError, isNull);
    await notifier.saveSettings(
      const Settings(user: UserSettings(name: 'New')),
    );
    expect(await kept.exists(), isFalse);
  });
}
