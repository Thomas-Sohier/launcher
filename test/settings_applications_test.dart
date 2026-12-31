// Settings › Applications: the list, an application's sub-page and the game
// folders sub-page, driven by the controller through the shell.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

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

  @override
  Future<List<GameExecutable>> suggestions() async => suggested;

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async {
    if (scanError case final error?) throw GameLibraryException(error);
    return const [
      GameExecutable(path: '/games/Hades/Hades.exe', title: 'Hades'),
    ];
  }

  String? scanError;

  List<GameExecutable> suggested = const [];
}

/// One installed-application source, its pictures named after the source id.
class _Source implements AppSourcePort {
  _Source(this.kind, this.applications, {this.pictures = const {}});

  @override
  final CatalogSourceKind kind;
  final List<SourceApplication> applications;
  final Map<String, List<int>> pictures;

  @override
  Future<List<SourceApplication>> scan() async => applications;

  @override
  Future<GameArtwork?> artwork(SourceApplication application) async =>
      switch (pictures[application.sourceId]) {
        final bytes? => GameArtwork(Uint8List.fromList(bytes)),
        null => null,
      };
}

const _png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4];

SourceApplication _flatpak(String id, String title) => SourceApplication(
  sourceId: id,
  title: title,
  launchSpec: ApplicationLaunchSpec(
    executable: 'flatpak',
    arguments: ['run', id],
  ),
);

SourceApplication _desktop(String title, String program) => SourceApplication(
  sourceId: '$program.desktop',
  title: title,
  launchSpec: ApplicationLaunchSpec(executable: program),
);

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

/// The same with Flatpaks off the home screen, as on a console where only
/// chosen applications get a tile.
final _quiet = _config.replaceFirst(
  'language = "en"',
  'language = "en"\nsource_flatpak = false',
);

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

  /// Walks the sidebar down to [title], then into its page.
  Future<void> openCategory(String title) async {
    while (nav.category.title != title) {
      final before = nav.categoryIndex;
      await press([NavKey.down]);
      expect(nav.categoryIndex, greaterThan(before), reason: title);
    }
    await press([NavKey.right]);
  }

  Future<void> openOne() async {
    await openCategory('Applications');
    await press([NavKey.down, NavKey.a]);
    expect(nav.subPage, const ApplicationSubPage('one', 1));
  }
}

Future<_Harness> _harness({
  String config = _config,
  List<AppSourcePort> sources = const [],
  List<GameExecutable> programs = const [],
}) async {
  final dir = Directory.systemTemp.createTempSync('settings_apps');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/config.toml')..writeAsStringSync(config);
  final input = ManualInputService();
  await input.start([]);
  addTearDown(input.dispose);
  final container = ProviderContainer(
    overrides: [
      configLoaderProvider.overrideWithValue(
        ConfigLoader(explicitPath: file.path),
      ),
      gameLibraryPortProvider.overrideWithValue(
        _Library()..suggested = programs,
      ),
      appSourcePortsProvider.overrideWithValue(sources),
      appSourceCacheRootProvider.overrideWithValue('${dir.path}/cache'),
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
  testWidgets('a row without effect says why', (tester) async {
    const entry = MenuEntry(
      id: 'a',
      title: 'A',
      exec: 'a',
      guideAction: GuideAction.close,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: LauncherTheme(accent: Colors.cyan),
          strings: const AppStrings('en'),
          assetsRoot: '',
          child: LauncherStyleScope.settings(
            child: Material(
              child: ApplicationRowTile(
                def: kApplicationRows.firstWhere(
                  (row) => row.field == ApplicationField.pause,
                ),
                entry: entry,
                settings: const Settings(),
                selected: false,
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.text('Only when the Guide button opens the pause menu'),
      findsOneWidget,
    );
  });

  test('list, sub-page and back: the cursor comes back to its row', () async {
    final h = await _harness();
    await h.openCategory('Applications');
    expect(h.nav.category.title, 'Applications');
    expect(h.nav.rowIndex, 0);

    await h.press([NavKey.down, NavKey.down, NavKey.a]);
    expect(h.nav.subPage, const ApplicationSubPage('two', 2));
    expect(h.nav.rowIndex, ApplicationField.values.first.index);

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

  test('L/R stay on a sub-page, leaving Settings drops it', () async {
    final h = await _harness();
    await h.openOne();
    final page = h.nav;
    await h.press([NavKey.r, NavKey.l, NavKey.plus, NavKey.minus]);
    expect(h.nav, page);

    await h.press([NavKey.b, NavKey.r]);
    expect(h.nav.category.title, 'Controllers');
    // Back on the application the list was left on.
    await h.press([NavKey.l, NavKey.a]);
    expect(h.nav.subPage, page.subPage);
    h.shell.leaveSettings();
    expect(h.nav.subPage, isNull);
    expect(h.shell.state, ShellMode.home);
  });

  test('adding an application lands the cursor on its row', () async {
    final h = await _harness();
    await h.openCategory('Applications');
    await h.press([NavKey.a]);
    expect(h.nav.subPage, const AddApplicationSubPage(0));
    // Nothing installed: the only row opens the browser.
    await h.press([NavKey.down, NavKey.a]);
    expect(h.browser!.picker, FolderPicker.application);
    // B in the browser goes back to the page.
    await h.press([NavKey.b]);
    expect(h.browser, isNull);
    expect(h.nav.subPage, const AddApplicationSubPage(0));

    await h.press([NavKey.a, NavKey.a, NavKey.a]);
    await h.until(() => h.entries.length == 3);
    expect(h.browser, isNull);
    expect(h.entries.last.id, manualEntryId('/apps/new.sh'));
    await h.until(() => h.nav.subPage == null && h.nav.rowIndex == 3);
  });

  group('installed applications', () {
    Future<_Harness> open({
      String? config,
      List<GameExecutable> programs = const [],
    }) async {
      final h = await _harness(
        config: config ?? _quiet,
        sources: [
          _Source(
            CatalogSourceKind.flatpak,
            [_flatpak('org.x.Tube', 'Tube'), _flatpak('org.x.Kodi', 'Kodi')],
            pictures: const {'org.x.Tube': _png},
          ),
          _Source(CatalogSourceKind.desktop, [
            _desktop('Longshot', '/opt/Longshot.AppImage'),
            _desktop('Another Two', '/usr/bin/two'),
          ]),
        ],
        programs: programs,
      );
      final subscription = h.container.listen(
        installedApplicationsProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      await h.openCategory('Applications');
      await h.press([NavKey.a]);
      await h.until(
        () => h.container.read(installedApplicationsProvider).hasValue,
      );
      return h;
    }

    List<(String, InstalledStatus)> listed(_Harness h) => [
      for (final application
          in h.container.read(installedApplicationsProvider).value!)
        (application.title, application.status),
    ];

    test('every kind in one list, the file browser after it', () async {
      final h = await open(
        programs: const [
          GameExecutable(path: '/games/Prey/Prey.exe', title: 'Prey'),
          // The same application as its desktop entry: listed once.
          GameExecutable(path: '/opt/Longshot.AppImage', title: 'Longshot'),
        ],
      );
      expect(listed(h), const [
        // Started by the entry "two", with a full path.
        ('Another Two', InstalledStatus.added),
        ('Kodi', InstalledStatus.available),
        ('Longshot', InstalledStatus.available),
        ('Prey', InstalledStatus.available),
        ('Tube', InstalledStatus.available),
      ]);

      await h.press([NavKey.a]);
      expect(h.entries, hasLength(2));
      expect(h.browser, isNull);

      await h.press(List.filled(5, NavKey.down));
      expect(h.nav.rowIndex, 5);
      await h.press([NavKey.a]);
      expect(h.browser!.picker, FolderPicker.application);
    });

    test('A adds with its picture and stays; Y opens the browser', () async {
      final h = await open();
      h.notifier.moveTo(3);
      await h.press([NavKey.a]);
      await h.until(() => h.entries.length == 3);

      final tube = h.entries.last;
      expect((tube.title, tube.exec), ('Tube', 'flatpak'));
      expect(tube.args, ['run', 'org.x.Tube']);
      // Copied beside the configuration: the cache can be emptied.
      expect(tube.icon, 'icons/${tube.id}.png');
      expect(
        File('${h.file.parent.path}/${tube.icon}').readAsBytesSync(),
        _png,
      );
      expect(h.nav.subPage, const AddApplicationSubPage(0));
      expect(h.nav.rowIndex, 3);
      expect(listed(h).last, const ('Tube', InstalledStatus.added));

      await h.press([NavKey.a]);
      expect(h.entries, hasLength(3));
      await h.press([NavKey.y]);
      expect(h.browser!.picker, FolderPicker.application);
    });

    test('a program keeps the id the file browser gives it', () async {
      const path = '/games/Tool/Tool.AppImage';
      final h = await open(
        programs: const [GameExecutable(path: path, title: 'A Tool')],
      );
      await h.press([NavKey.a]);
      await h.until(() => h.entries.length == 3);
      expect(h.entries.last.id, manualEntryId(path));
      expect(h.entries.last.title, 'A Tool');
      expect(h.entries.last.icon, isNull);
    });

    test('a source shown on the home screen is not offered twice', () async {
      final h = await open(
        config: _config.replaceFirst(
          'language = "en"',
          'language = "en"\nsource_flatpak = true\nsource_desktop = false\n'
              'hidden_entries = ["flatpak:org.x.Kodi"]',
        ),
      );
      await h.until(
        () => listed(h).contains(const ('Tube', InstalledStatus.automatic)),
      );
      // Taken off the home screen by hand: it can be added back.
      expect(listed(h), contains(('Kodi', InstalledStatus.available)));
    });

    test('an entry written by hand with other options is recognised', () async {
      final h = await open(
        config:
            '$_quiet\n[[menu.entry]]\nid = "tube"\ntitle = "My tube"\n'
            'exec = "/usr/bin/flatpak"\n'
            'args = ["run", "--branch=stable", "org.x.Tube"]\n',
      );
      expect(listed(h).last, const ('Tube', InstalledStatus.added));
    });
  });

  test('every text field is typed with the keyboard', () async {
    final h = await _harness();
    await h.openOne();

    await h.go(ApplicationField.name);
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

    await h.go(ApplicationField.name);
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
    expect(h.nav.rowIndex, ApplicationField.performance.index);
  });

  test('switch, image, folder and file', () async {
    final h = await _harness();
    await h.openOne();

    await h.go(ApplicationField.fullscreen);
    await h.press([NavKey.a]);
    await h.until(() => !h.one.fullscreen);

    await h.go(ApplicationField.image);
    await h.press([NavKey.a, NavKey.down, NavKey.down, NavKey.a, NavKey.a]);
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
    (
      'the browser',
      ApplicationField.image,
      [NavKey.a, NavKey.down, NavKey.down, NavKey.a],
    ),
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
    await h.press([NavKey.right]);
    h.notifier.moveTo(
      h.nav.category.rows.indexWhere(
        (r) => r.action == SettingsRowAction.editUserName,
      ),
    );
    await h.press([NavKey.a]);
    expect(h.keyboard!.request.initialText, 'Kiosk');
    await h.press([NavKey.b]);
    expect(h.container.read(settingsProvider).user.name, 'Kiosk');

    await h.press([NavKey.a]);
    await h.type('Zoé');
    await h.until(() => h.container.read(settingsProvider).user.name == 'Zoé');
  });

  test('touch: a row is selected then opened, a choice answered', () async {
    final h = await _harness();
    await h.openCategory('Applications');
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

  group('library', () {
    final config = _config.replaceFirst(
      'language = "en"',
      'language = "en"\ngame_folders = ["/games", "/empty"]',
    );
    Future<_Harness> open(String label) async {
      final h = await _harness(
        config: config,
        sources: [
          _Source(CatalogSourceKind.flatpak, [_flatpak('org.x.Tube', 'Tube')]),
          for (final kind in [
            CatalogSourceKind.steam,
            CatalogSourceKind.desktop,
            CatalogSourceKind.emulation,
          ])
            _Source(kind, const []),
        ],
      );
      await h.openCategory('Library');
      h.notifier.moveTo(
        h.nav.category.rows.indexWhere((r) => r.label == label),
      );
      expect(h.nav.row!.label, label);
      return h;
    }

    test('one row scans every source and folder, and dates it', () async {
      final h = await open('Refresh the catalogue');
      final summary = h.container.listen(librarySummaryProvider, (_, _) {});
      addTearDown(summary.close);
      expect(summary.read().scan, const LibraryScanIdle());

      h.shell.navigate(NavKey.a);
      expect(summary.read().scan, isA<LibraryScanRunning>());
      await h.until(() => summary.read().scan is LibraryScanIdle);
      expect(summary.read().scan.last, isNotNull);
      expect(summary.read().total, 2);
      expect(summary.read().sources[CatalogSourceKind.flatpak], ['Tube']);
      expect(summary.read().folderGames, {'/games': 1, '/empty': 0});
      expect(
        h.container.read(toastProvider)?.message,
        'Catalogue refreshed · 2 items indexed',
      );
    });

    test('a scan that fails says so and keeps the date', () async {
      final h = await open('Refresh the catalogue');
      (h.container.read(gameLibraryPortProvider) as _Library).scanError =
          'broken';
      await h.press([NavKey.a]);
      await h.until(() => h.container.read(toastProvider) != null);
      expect(
        h.container.read(toastProvider)!.message,
        startsWith('Could not scan the game folders'),
      );
      expect(h.container.read(libraryScanProvider), const LibraryScanIdle());
    });

    test('the Windows runner is set with the controller', () async {
      final h = await open('Windows executable runner (.exe)');
      String runner() => h.container.read(settingsProvider).sources.exeRunner;
      expect(runner(), '');
      await h.press([NavKey.a, NavKey.right, NavKey.a]);
      await h.until(() => runner().isNotEmpty);
      expect(runner(), 'umu-run');
    });
  });

  test('favourite and hidden switches write the tile of the entry', () async {
    final h = await _harness();
    await h.openOne();
    HomeSettings home() => h.container.read(settingsProvider).home;

    await h.go(ApplicationField.favorite);
    await h.press([NavKey.a]);
    await h.until(() => home().favoriteEntries.contains('local:one'));

    await h.go(ApplicationField.hidden);
    await h.press([NavKey.a]);
    await h.until(() => home().hiddenEntryIds.contains('local:one'));
    // Hidden, it cannot be a favourite: that row is skipped.
    expect(home().favoriteEntries, isEmpty);
    await h.press([NavKey.up]);
    expect(h.nav.rowIndex, ApplicationField.image.index);

    await h.go(ApplicationField.hidden);
    await h.press([NavKey.a]);
    await h.until(() => home().hiddenEntryIds.isEmpty);
    expect(h.entries, hasLength(2));
  });

  test('the performance profile opens on the application, B returns', () async {
    final h = await _harness();
    await h.openOne();
    await h.go(ApplicationField.performance);
    await h.press([NavKey.a]);
    const page = ApplicationSubPage('one', 1);
    expect(h.nav.subPage, const GameConfigSubPage(1, from: page));
    GameConfigMode mode() => h.container.read(gameConfigNavProvider).mode;
    expect(mode(), isA<PerGameConfig>());
    expect((mode() as PerGameConfig).game.id, 'local:one');

    await h.press([NavKey.b]);
    expect(h.nav.subPage, page);
    expect(h.nav.rowIndex, ApplicationField.performance.index);
    expect(mode(), isA<GlobalGameConfig>());

    // The same from the list, with Y.
    await h.press([NavKey.b, NavKey.down, NavKey.y]);
    expect(h.nav.subPage, const GameConfigSubPage(2));
    expect((mode() as PerGameConfig).game.id, 'local:two');
    await h.press([NavKey.b]);
    expect((h.nav.subPage, h.nav.rowIndex), (null, 2));
  });

  group('filter', () {
    const config =
        '$_config\n[[menu.entry]]\nid = "kodi"\ntitle = "Kodi"\n'
        'exec = "flatpak"\nargs = ["run", "tv.kodi.Kodi"]\n'
        '\n[[menu.entry]]\nid = "hades"\ntitle = "Hades"\n'
        'exec = "umu-run"\nargs = ["/g/Hades/Hades.exe"]\n';

    test('X cycles it and the cursor only walks what is shown', () async {
      final h = await _harness(config: config);
      ApplicationFilter filter() => h.container.read(applicationFilterProvider);
      await h.openCategory('Applications');
      await h.press([NavKey.down, NavKey.x]);
      expect(filter(), ApplicationFilter.games);
      // "One" is gone from the list: the cursor lands on a shown row.
      expect(h.nav.rowIndex, isIn([0, 4]));
      h.notifier.moveTo(0);
      await h.press([NavKey.down]);
      expect(h.nav.rowIndex, 4);
      await h.press([NavKey.down]);
      expect(h.nav.rowIndex, 4);
      await h.press([NavKey.a]);
      expect(h.nav.subPage, const ApplicationSubPage('hades', 4));
      await h.press([NavKey.b, NavKey.x]);
      expect(filter(), ApplicationFilter.media);
      h.notifier.moveTo(0);
      await h.press([NavKey.down]);
      expect(h.nav.rowIndex, 3);
      await h.press([NavKey.x, NavKey.x]);
      expect(filter(), ApplicationFilter.all);
    });

    test('the finger picks one; an added application is shown', () async {
      final h = await _harness(config: config);
      await h.openCategory('Applications');
      h.shell.touch(
        const TouchItem(TouchArea.settingsRow, ApplicationFilter.media),
      );
      expect(
        h.container.read(applicationFilterProvider),
        ApplicationFilter.media,
      );
      h.notifier.showApplication('one');
      expect(
        h.container.read(applicationFilterProvider),
        ApplicationFilter.all,
      );
      expect(h.nav.rowIndex, 1);
    });

    test('kinds are told from the command', () {
      ApplicationFilter kind(String title, String exec, [List<String>? args]) =>
          applicationKind(
            MenuEntry(id: 'x', title: title, exec: exec, args: args ?? []),
          );
      expect(kind('Celeste', '/home/a/Games/Celeste'), ApplicationFilter.games);
      expect(
        kind('Balatro', 'steam', ['-applaunch', '2379780']),
        ApplicationFilter.games,
      );
      expect(
        kind('Moonlight', 'flatpak', ['run', 'com.moonlight_stream.Moonlight']),
        ApplicationFilter.media,
      );
      expect(kind('Firefox', 'firefox'), ApplicationFilter.apps);
    });
  });

  test('touch: the buttons of a line do what the controller does', () async {
    final h = await _harness();
    await h.openCategory('Applications');
    h.shell.touch(
      const TouchItem(TouchArea.settingsRow, SettingsRowTouch(2, NavKey.y)),
    );
    await pumpEventQueue();
    expect(h.nav.subPage, const GameConfigSubPage(2));
    await h.press([NavKey.b]);
    h.shell.touch(
      const TouchItem(TouchArea.settingsRow, SettingsRowTouch(0, NavKey.a)),
    );
    await pumpEventQueue();
    expect(h.nav.subPage, const AddApplicationSubPage(0));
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
          detectedApplicationsProvider.overrideWithValue(const []),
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

      expect(find.byType(ApplicationTitle).evaluate().length, lessThan(30));
      expect(find.text('App 59').hitTestable(), findsOneWidget);
      final top = tester.getTopLeft(find.text('App 59'));

      expect(nav.openApplication('app-59'), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(GroupedListPage), findsNothing);
      nav.closeSubPage();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('App 59')), top);
    });

    testWidgets('Sync library button is reachable beside Add an application', (
      tester,
    ) async {
      final container = await pump(tester, 2);
      final nav = container.read(settingsNavProvider.notifier);
      final apps = kSettingsSchema.indexWhere((c) => c.listsApplications);
      nav.selectCategory(apps);
      nav.intoContent();
      expect(container.read(settingsNavProvider).rowIndex, 0);

      // Left moves to Sync library (-1); another Left has no sibling (sidebar).
      expect(nav.alongLine(-1), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, -1);
      expect(nav.alongLine(-1), isFalse);

      // Right moves back to Add an application (0).
      expect(nav.alongLine(1), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 0);
      expect(nav.alongLine(1), isFalse);

      // Down from Sync library goes straight to the first application (row 1).
      expect(nav.alongLine(-1), isTrue);
      expect(nav.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 1);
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
