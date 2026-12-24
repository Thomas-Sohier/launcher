// Settings › Applications: the list, an application's sub-page and the game
// folders sub-page, driven by the controller through the shell.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// One root, `/apps`, holding one file of each kind.
class _Library extends LinuxGameLibrary {
  _Library() : super(environment: const {});

  @override
  Future<List<String>> roots() async => ['/apps'];

  @override
  Future<List<String>> applicationRoots() async => ['/apps'];

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      const [];

  @override
  Future<List<String>> images(String folder) async => ['/apps/cover.png'];

  @override
  Future<List<String>> applications(String folder) async => ['/apps/new.sh'];
}

const _config = '''
[settings]
user_name = "Kiosk"
language = "en"

[[menu]]
name = "Apps"

[[menu.entry]]
id = "one"
title = "One"
exec = "one"
args = ["run", "two words"]

[[menu.entry]]
id = "two"
title = "Two"
exec = "two"
''';

/// The application list, the sub-page of "one", and the shell's keys.
class _Harness {
  _Harness(this.container, this.shell, this.file);

  final ProviderContainer container;
  final ShellController shell;
  final File file;

  SettingsNavState get nav => container.read(settingsNavProvider);
  SettingsNavNotifier get notifier =>
      container.read(settingsNavProvider.notifier);
  FilePanel? get browser => container.read(filePanelProvider);
  TextEntryState? get keyboard => container.read(textEntryProvider);
  LauncherModal? get prompt => container.read(modalProvider);
  List<MenuEntry> get entries =>
      container.read(configProvider).value!.allEntries;
  MenuEntry get one => container.read(configProvider).value!.entryById('one')!;

  Future<void> press(List<NavKey> keys) async {
    for (final key in keys) {
      shell.navigate(key);
      await pumpEventQueue();
    }
  }

  /// Waits for a save (real file I/O) to land.
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await pumpEventQueue();
    expect(done(), isTrue);
  }

  /// Puts the cursor of the open sub-page on [field].
  Future<void> go(ApplicationField field) async {
    notifier.moveTo(field.index);
    expect(nav.rowIndex, field.index);
  }

  /// Replaces the text of the open keyboard with [text] and validates.
  Future<void> type(String text) async {
    expect(keyboard, isNotNull);
    final entry = container.read(textEntryProvider.notifier);
    while (keyboard!.keyboard.text.isNotEmpty) {
      entry.edit((k) => k.moveCaret(k.length).backspace());
    }
    entry.edit((k) => k.insert(text));
    await press([NavKey.plus]);
  }

  Future<void> openOne() async {
    await press([...List.filled(5, NavKey.down), NavKey.right]);
    await press([NavKey.down, NavKey.a]);
    expect(nav.subPage, const ApplicationSubPage('one', 1));
  }
}

Future<_Harness> _harness() async {
  final dir = Directory.systemTemp.createTempSync('settings_apps');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/config.toml')..writeAsStringSync(_config);
  final input = ManualInputService();
  await input.start([]);
  addTearDown(input.dispose);
  final container = ProviderContainer(
    overrides: [
      configLoaderProvider.overrideWithValue(
        ConfigLoader(explicitPath: file.path),
      ),
      gameLibraryPortProvider.overrideWithValue(_Library()),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      compositorWarningProvider.overrideWithValue(null),
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  final subscription = container.listen(settingsNavProvider, (_, _) {});
  addTearDown(subscription.close);
  final shell = container.read(shellControllerProvider.notifier);
  shell.openSettings();
  return _Harness(container, shell, file);
}

void main() {
  test('list, sub-page and back: the cursor comes back to its row', () async {
    final h = await _harness();
    await h.press([...List.filled(5, NavKey.down), NavKey.right]);
    expect(h.nav.category.title, 'Applications');
    expect(h.nav.rowIndex, 0);

    await h.press([NavKey.down, NavKey.down, NavKey.a]);
    expect(h.nav.subPage, const ApplicationSubPage('two', 2));
    expect(h.nav.rowIndex, ApplicationField.name.index);

    await h.press([NavKey.b]);
    expect(h.nav.subPage, isNull);
    expect((h.nav.onContent, h.nav.rowIndex), (true, 2));

    // Left stays on the sub-page; B goes back one level.
    await h.press([NavKey.a, NavKey.left]);
    expect(h.nav.subPage, const ApplicationSubPage('two', 2));
    expect(h.nav.onContent, isTrue);
    await h.press([NavKey.b]);
    expect(h.nav.subPage, isNull);
    expect(h.nav.onContent, isTrue);

    await h.press([NavKey.b]);
    expect(h.nav.onContent, isFalse);
  });

  test('L/R and leaving Settings drop the sub-page', () async {
    final h = await _harness();
    await h.openOne();
    await h.press([NavKey.r]);
    expect(h.nav.subPage, isNull);
    expect(h.nav.category.title, 'Controllers');

    await h.press([NavKey.l, NavKey.down, NavKey.a]);
    expect(h.nav.subPage, isNotNull);
    h.shell.leaveSettings();
    expect(h.nav.subPage, isNull);
    expect(h.shell.state, ShellMode.home);
  });

  test('adding an application lands the cursor on its row', () async {
    final h = await _harness();
    await h.press([...List.filled(5, NavKey.down), NavKey.right, NavKey.a]);
    expect(h.browser!.picker, FolderPicker.application);

    await h.press([NavKey.a, NavKey.a]);
    await h.until(() => h.entries.length == 3);
    expect(h.browser, isNull);
    expect(h.entries.last.id, manualEntryId('/apps/new.sh'));
    await h.until(() => h.nav.rowIndex == 3);
  });

  test('every text field is typed with the keyboard', () async {
    final h = await _harness();
    await h.openOne();

    await h.press([NavKey.a]);
    expect(h.keyboard!.request.initialText, 'One');
    await h.type('  Uno  ');
    await h.until(() => h.one.title == 'Uno');

    await h.go(ApplicationField.subtitle);
    await h.press([NavKey.a]);
    await h.type('Arcade');
    await h.until(() => h.one.subtitle == 'Arcade');
    await h.press([NavKey.a]);
    await h.type('');
    await h.until(() => h.one.subtitle == null);

    await h.go(ApplicationField.badge);
    await h.press([NavKey.a]);
    expect(h.keyboard!.request.maxLength, 6);
    await h.type('PC');
    await h.until(() => h.one.badge == 'PC');

    await h.go(ApplicationField.command);
    await h.press([NavKey.a]);
    // A command cannot be emptied.
    await h.type('');
    expect(h.keyboard, isNotNull);
    await h.type('other');
    await h.until(() => h.one.exec == 'other');

    await h.go(ApplicationField.arguments);
    await h.press([NavKey.a]);
    expect(h.keyboard!.request.initialText, 'run "two words"');
    await h.type(r'-a "b c" d\ e ""');
    await h.until(() => h.one.args.length == 4);
    expect(h.one.args, ['-a', 'b c', 'd e', '']);
    final saved = await h.container.read(configLoaderProvider).load();
    expect(saved.entryById('one')!.args, h.one.args);
  });

  test('a cancelled text or an unclosed quote saves nothing', () async {
    final h = await _harness();
    await h.openOne();
    final before = h.file.readAsStringSync();

    await h.press([NavKey.a, NavKey.x, NavKey.b]);
    expect(h.keyboard, isNull);

    await h.go(ApplicationField.arguments);
    await h.press([NavKey.a]);
    await h.type('"open');
    expect(
      h.container.read(toastProvider)?.message,
      'Unclosed quote: nothing was saved',
    );
    expect(h.file.readAsStringSync(), before);
  });

  test('multi-value rows use A, ←/→, A to save and B to cancel', () async {
    final h = await _harness();
    await h.openOne();

    await h.go(ApplicationField.pause);
    await h.press([NavKey.right]);
    expect(h.one.profile, AppProfile.pausable);
    await h.press([NavKey.a, NavKey.right, NavKey.b]);
    expect(h.one.profile, AppProfile.pausable);
    await h.press([NavKey.a, NavKey.right, NavKey.a]);
    await h.until(() => h.one.profile == AppProfile.realtime);

    await h.go(ApplicationField.guideButton);
    await h.press([NavKey.a, NavKey.right, NavKey.a]);
    await h.until(() => h.one.guideAction == GuideAction.background);
    // Without the menu the pause profile has no effect: it is skipped.
    await h.press([NavKey.down]);
    expect(h.nav.rowIndex, ApplicationField.remove.index);
  });

  test('switch, image, folder and file', () async {
    final h = await _harness();
    await h.openOne();

    await h.go(ApplicationField.fullscreen);
    await h.press([NavKey.a]);
    await h.until(() => !h.one.fullscreen);

    await h.go(ApplicationField.image);
    await h.press([NavKey.a, NavKey.a]);
    expect(h.browser!.target, 'one');
    await h.press([NavKey.a]);
    await h.until(() => h.one.icon == '/apps/cover.png');
    await h.press([NavKey.y]);
    await h.until(() => h.one.icon == null);

    await h.go(ApplicationField.workingFolder);
    // The root, then "Use this folder".
    await h.press([NavKey.a, NavKey.a, NavKey.a]);
    await h.until(() => h.one.cwd == '/apps');
    await h.press([NavKey.y]);
    await h.until(() => h.one.cwd == null);

    // B at the roots closes the browser, on the same row.
    await h.press([NavKey.a, NavKey.b]);
    expect(h.browser, isNull);
    expect(h.nav.rowIndex, ApplicationField.workingFolder.index);

    await h.go(ApplicationField.file);
    await h.press([NavKey.a, NavKey.a, NavKey.a]);
    await h.until(() => h.one.exec == '/apps/new.sh');
    expect(h.one.title, 'new');
    expect(h.entries, hasLength(2));
  });

  test('removal asks first; cancel is the default', () async {
    final h = await _harness();
    await h.openOne();
    await h.go(ApplicationField.remove);

    await h.press([NavKey.a]);
    expect(h.prompt, isA<RemoveConfirmState>());
    await h.press([NavKey.a]);
    expect(h.prompt, isNull);
    expect(h.entries, hasLength(2));

    await h.press([NavKey.a, NavKey.down, NavKey.b]);
    expect(h.entries, hasLength(2));

    await h.press([NavKey.a, NavKey.down, NavKey.a]);
    await h.until(() => h.entries.length == 1);
    expect(h.nav.subPage, isNull);
    // The row that slid up into the gap.
    expect((h.nav.onContent, h.nav.rowIndex), (true, 1));
    expect(h.entries.single.id, 'two');
  });

  test('a reload that disables the row being set lets go of it', () async {
    final h = await _harness();
    await h.openOne();
    await h.go(ApplicationField.pause);
    await h.press([NavKey.a]);
    expect(h.nav.editValue, isNotNull);

    h.file.writeAsStringSync(
      _config.replaceFirst(
        'id = "one"\n',
        'id = "one"\nguide_action = "close"\n',
      ),
    );
    await h.container.read(configProvider.notifier).reloadIfChanged();
    await h.until(() => h.one.guideAction == GuideAction.close);

    expect(h.nav.editValue, isNull);
    expect(h.nav.rowIndex, ApplicationField.guideButton.index);
  });

  for (final (name, field, keys) in [
    ('the keyboard', ApplicationField.name, [NavKey.a]),
    ('the browser', ApplicationField.image, [NavKey.a]),
    ('the prompt', ApplicationField.remove, [NavKey.a]),
    ('a value being set', ApplicationField.guideButton, [NavKey.a]),
  ]) {
    test('the entry reloaded away under $name returns to the list', () async {
      final h = await _harness();
      await h.openOne();
      await h.go(field);
      await h.press(keys);

      h.file.writeAsStringSync(
        _config.replaceFirst(
          RegExp(r'\[\[menu\.entry\]\]\nid = "one"[^\[]*args = [^\n]*\n\n'),
          '',
        ),
      );
      await h.container.read(configProvider.notifier).reloadIfChanged();
      await h.until(() => h.entries.length == 1);

      expect(h.nav.subPage, isNull);
      expect(h.nav.activity, const Browsing());
      expect(h.keyboard, isNull);
      expect(h.browser, isNull);
      expect(h.prompt, isNull);
      expect(h.entries.single.title, 'Two');
    });
  }

  test('the profile name is typed; cancelled, the default stays', () async {
    final h = await _harness();
    await h.press([NavKey.right, NavKey.a]);
    expect(h.keyboard!.request.initialText, 'Kiosk');
    await h.press([NavKey.b]);
    expect(h.container.read(settingsProvider).user.name, 'Kiosk');

    await h.press([NavKey.a]);
    await h.type('Zoé');
    await h.until(() => h.container.read(settingsProvider).user.name == 'Zoé');
  });

  test('touch: a row is selected then opened, a choice answered', () async {
    final h = await _harness();
    await h.press([...List.filled(5, NavKey.down), NavKey.right]);
    Future<void> tap(TouchTarget target) async {
      h.shell.touch(target);
      await pumpEventQueue();
    }

    const one = TouchItem(TouchArea.settingsRow, 1);
    await tap(one);
    expect((h.nav.subPage, h.nav.rowIndex), (null, 1));
    await tap(one);
    expect(h.nav.subPage, isNotNull);

    final remove = TouchItem(
      TouchArea.settingsRow,
      ApplicationField.remove.index,
    );
    await tap(remove);
    await tap(remove);
    const cancel = TouchItem(TouchArea.choice, RemoveChoice.cancel);
    await tap(cancel);
    expect(h.prompt, isNull);

    // The breadcrumb is B.
    await tap(const TouchKey(NavKey.b));
    expect(h.nav.subPage, isNull);
  });

  group('page', () {
    Future<ProviderContainer> pump(WidgetTester tester, int count) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final container = ProviderContainer(
        overrides: [
          assetsRootProvider.overrideWithValue('/unused'),
          configProvider.overrideWith(() => _ManyApps(count)),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SettingsContainer()),
        ),
      );
      return container;
    }

    testWidgets('a long list is lazy and keeps its place', (tester) async {
      final container = await pump(tester, 200);
      final nav = container.read(settingsNavProvider.notifier);
      final apps = kSettingsSchema.indexWhere((c) => c.listsApplications);
      nav.selectCategory(apps);
      nav.intoContent();
      for (var i = 0; i < 60; i++) {
        nav.down();
      }
      await tester.pumpAndSettle();

      expect(find.byType(LibraryRow).evaluate().length, lessThan(30));
      expect(find.text('App 59').hitTestable(), findsOneWidget);
      final top = tester.getTopLeft(find.text('App 59'));

      expect(nav.openApplication('app-59'), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(LibraryRow), findsNothing);
      nav.closeSubPage();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('App 59')), top);
    });

    testWidgets('long values never overflow', (tester) async {
      final container = await pump(tester, 1);
      final nav = container.read(settingsNavProvider.notifier);
      final apps = kSettingsSchema.indexWhere((c) => c.listsApplications);
      nav.selectCategory(apps);
      nav.intoContent();
      nav.down();
      nav.openApplication('app-0');
      await tester.pumpAndSettle();
      for (final field in ApplicationField.values) {
        nav.moveTo(field.index);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: field.name);
      }
    });
  });
}

class _ManyApps extends ConfigNotifier {
  _ManyApps(this.count);

  final int count;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(language: 'en'),
    sections: [
      MenuSection(
        name: 'Apps',
        entries: [
          for (var i = 0; i < count; i++)
            MenuEntry(
              id: 'app-$i',
              title: 'App $i',
              exec: '/a/very/long/path/${'deeply/' * 30}program-$i',
              args: ['--option=${'x' * 200}'],
              cwd: '/a/very/long/folder/${'deeply/' * 30}',
              subtitle: 'subtitle ' * 30,
            ),
        ],
      ),
    ],
  );
}
