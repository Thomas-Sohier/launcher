import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _RecordingSounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}

class _FakeBrowser implements FileBrowserPort {
  _FakeBrowser({
    this.rootPaths = const ['/home/user', '/empty'],
    this.subfoldersByPath = const {},
  });

  final List<String> rootPaths;
  final Map<String, List<String>> subfoldersByPath;

  @override
  Future<List<String>> roots() async => rootPaths;

  @override
  Future<List<String>> applicationRoots() async => rootPaths;

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      subfoldersByPath[folder] ?? const [];

  @override
  Future<List<String>> images(String folder) async => const [];

  @override
  Future<List<String>> applications(String folder) async => const [];

  @override
  Future<List<String>> wireGuardConfigs(String folder) async => const [];
}

class _RecordingConfig extends ConfigNotifier {
  _RecordingConfig(this.settings);

  final Settings settings;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: settings, sections: const []);

  @override
  Future<void> saveSettings(Settings next) async {
    saved.add(next);
    state = AsyncData(LauncherConfig(settings: next, sections: const []));
  }
}

Future<
  ({
    ProviderContainer container,
    _RecordingSounds sounds,
    _RecordingConfig config,
  })
>
_createShell({
  FileBrowserPort? browser,
  Settings settings = const Settings(),
}) async {
  final input = ManualInputService();
  await input.start([]);
  final sounds = _RecordingSounds();
  final config = _RecordingConfig(settings);
  final container = ProviderContainer(
    overrides: [
      inputServiceProvider.overrideWithValue(input),
      soundEffectsProvider.overrideWithValue(sounds),
      fileBrowserPortProvider.overrideWithValue(browser ?? _FakeBrowser()),
      configProvider.overrideWith(() => config),
      settingsProvider.overrideWithValue(settings),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      compositorWarningProvider.overrideWithValue(null),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue(const []),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(input.dispose);
  await container.read(configProvider.future);
  container.read(shellControllerProvider.notifier).openSettings();
  sounds.played.clear();
  return (container: container, sounds: sounds, config: config);
}

Widget _wrap({
  required Widget child,
  double uiScale = 1.0,
  String language = 'en',
  ValueChanged<TouchTarget>? onTouch,
}) {
  Widget body = LauncherScope(
    theme: LauncherTheme(accent: Colors.cyan),
    strings: AppStrings(language),
    assetsRoot: '',
    uiScale: uiScale,
    child: child,
  );
  if (onTouch != null) {
    body = TouchInput(onTouch: onTouch, child: body);
  }
  return MaterialApp(home: Scaffold(body: body));
}

void main() {
  group('FileBrowserInput picksFile empty-folder guard', () {
    for (final picker in FolderPicker.values.where((p) => p.picksFile)) {
      test('A in empty folder plays boundary for $picker', () async {
        final env = await _createShell(
          browser: _FakeBrowser(
            rootPaths: const ['/empty'],
            subfoldersByPath: const {'/empty': []},
          ),
        );
        final shell = env.container.read(shellControllerProvider.notifier);
        await env.container
            .read(filePanelProvider.notifier)
            .open(picker, target: 'app-1');
        await env.container.read(filePanelProvider.notifier).browse('/empty');
        env.sounds.played.clear();

        shell.navigate(NavKey.a);
        await pumpEventQueue();

        expect(env.sounds.played, [SoundEffect.boundary]);
        expect(env.container.read(filePanelProvider), isNotNull);
        expect(env.config.saved, isEmpty);
      });
    }

    test('A at empty roots plays boundary', () async {
      final env = await _createShell(
        browser: _FakeBrowser(rootPaths: const []),
      );
      await env.container
          .read(filePanelProvider.notifier)
          .open(FolderPicker.gameFolder);
      env.sounds.played.clear();

      env.container.read(shellControllerProvider.notifier).navigate(NavKey.a);
      await pumpEventQueue();

      expect(env.sounds.played, [SoundEffect.boundary]);
      expect(env.container.read(filePanelProvider), isNotNull);
      expect(env.config.saved, isEmpty);
    });

    test(
      'A in empty folder still picks folder when picksFile is false',
      () async {
        final env = await _createShell(
          browser: _FakeBrowser(
            rootPaths: const ['/empty'],
            subfoldersByPath: const {'/empty': []},
          ),
        );
        await env.container
            .read(filePanelProvider.notifier)
            .open(FolderPicker.gameFolder);
        await env.container.read(filePanelProvider.notifier).browse('/empty');
        env.sounds.played.clear();

        env.container.read(shellControllerProvider.notifier).navigate(NavKey.a);
        await pumpEventQueue();

        expect(env.sounds.played, [SoundEffect.select]);
        expect(env.container.read(filePanelProvider), isNull);
      },
    );
  });

  group('FilePanelView A hint visibility', () {
    Future<void> pumpPanel(WidgetTester tester, FilePanel panel) async {
      await tester.pumpWidget(
        _wrap(
          child: LauncherStyleScope.settings(
            child: FilePanelView(panel: panel),
          ),
        ),
      );
    }

    testWidgets('omits A hint when loading', (tester) async {
      await pumpPanel(
        tester,
        FilePanel(
          roots: const ['/home/user'],
          path: '/home/user',
          folders: const ['/home/user/Games'],
          loading: true,
        ),
      );
      expect(find.widgetWithText(ControllerHint, 'A'), findsNothing);
      expect(find.widgetWithText(ControllerHint, 'Y'), findsOneWidget);
      expect(find.widgetWithText(ControllerHint, 'B'), findsOneWidget);
    });

    testWidgets('omits A hint in empty folder when picksFile is true', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        FilePanel(
          roots: const ['/empty'],
          path: '/empty',
          folders: const [],
          picker: FolderPicker.avatar,
        ),
      );
      expect(find.widgetWithText(ControllerHint, 'A'), findsNothing);
    });

    testWidgets('omits A hint at empty roots', (tester) async {
      await pumpPanel(tester, FilePanel(roots: const [], folders: const []));
      expect(find.widgetWithText(ControllerHint, 'A'), findsNothing);
    });

    testWidgets('shows Choose / Open / Select when action is available', (
      tester,
    ) async {
      await pumpPanel(
        tester,
        FilePanel(
          roots: const ['/photos'],
          path: '/photos',
          folders: const ['/photos/sub'],
          files: const ['/photos/me.png'],
          picker: FolderPicker.avatar,
        ),
      );
      expect(find.text('Choose'), findsOneWidget);

      await pumpPanel(
        tester,
        FilePanel(
          roots: const ['/photos'],
          path: '/photos',
          folders: const ['/photos/sub'],
          files: const ['/photos/me.png'],
          picker: FolderPicker.avatar,
          selected: 1,
        ),
      );
      expect(find.text('Open'), findsOneWidget);

      await pumpPanel(
        tester,
        FilePanel(roots: const ['/empty'], path: '/empty', folders: const []),
      );
      expect(find.text('Select'), findsOneWidget);
    });
  });

  group('TouchRouter blocking and FilePanel touch routing', () {
    test(
      'blocks sidebar, rows and GameConfigTouch while FilePanel is open',
      () async {
        final env = await _createShell(
          browser: _FakeBrowser(
            rootPaths: const ['/home/user'],
            subfoldersByPath: const {
              '/home/user': ['/home/user/A', '/home/user/B'],
            },
          ),
        );
        final shell = env.container.read(shellControllerProvider.notifier);
        final initialNav = env.container.read(settingsNavProvider);
        await env.container
            .read(filePanelProvider.notifier)
            .open(FolderPicker.gameFolder);
        env.sounds.played.clear();

        shell.touch(const TouchItem(TouchArea.settingsCategory, 3));
        shell.touch(const TouchItem(TouchArea.settingsRow, 0));
        shell.touch(const TouchItem(TouchArea.choice, TouchCategory(0)));
        shell.touch(const TouchItem(TouchArea.tile, 1));
        await pumpEventQueue();

        expect(env.container.read(settingsNavProvider), initialNav);
        expect(env.container.read(filePanelProvider)?.path, isNull);
        expect(env.container.read(filePanelProvider)?.selected, 0);
        expect(env.sounds.played, isEmpty);
      },
    );

    test(
      'first tap selects row with move sound, second tap activates it',
      () async {
        final env = await _createShell(
          browser: _FakeBrowser(
            rootPaths: const ['/home/user', '/media/usb'],
            subfoldersByPath: const {
              '/media/usb': ['/media/usb/Games'],
            },
          ),
        );
        final shell = env.container.read(shellControllerProvider.notifier);
        await env.container
            .read(filePanelProvider.notifier)
            .open(FolderPicker.gameFolder);
        env.sounds.played.clear();

        // Out of bounds ignored.
        shell.touch(const TouchItem(TouchArea.filePanel, 5));
        expect(env.container.read(filePanelProvider)?.selected, 0);
        expect(env.sounds.played, isEmpty);

        // First tap on row 1 selects it.
        shell.touch(const TouchItem(TouchArea.filePanel, 1));
        expect(env.container.read(filePanelProvider)?.selected, 1);
        expect(env.container.read(filePanelProvider)?.path, isNull);
        expect(env.sounds.played, [SoundEffect.move]);

        // Second tap on row 1 activates (browses into /media/usb).
        shell.touch(const TouchItem(TouchArea.filePanel, 1));
        await pumpEventQueue();
        expect(env.container.read(filePanelProvider)?.path, '/media/usb');
        expect(env.sounds.played, [SoundEffect.move, SoundEffect.select]);
      },
    );

    test('ignores filePanel row taps while loading', () async {
      final env = await _createShell();
      env.container.read(filePanelProvider.notifier).state = FilePanel(
        roots: const ['/a', '/b'],
        folders: const ['/a', '/b'],
        loading: true,
      );
      env.sounds.played.clear();

      final shell = env.container.read(shellControllerProvider.notifier);
      shell.touch(const TouchItem(TouchArea.filePanel, 1));
      shell.touch(const TouchItem(TouchArea.filePanel, 0));
      await pumpEventQueue();

      expect(env.container.read(filePanelProvider)?.selected, 0);
      expect(env.sounds.played, isEmpty);
    });

    testWidgets(
      'FilePanelView emits TouchItem for rows and TouchKey for hints',
      (tester) async {
        final touched = <TouchTarget>[];
        await tester.pumpWidget(
          _wrap(
            onTouch: touched.add,
            child: LauncherStyleScope.settings(
              child: FilePanelView(
                panel: FilePanel(
                  roots: const ['/home/user'],
                  path: '/home/user',
                  folders: const ['/home/user/Games', '/home/user/Music'],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Games'));
        await tester.tap(find.text('Back'));
        await tester.tap(find.text('Show hidden folders'));

        expect(touched, const [
          TouchItem(TouchArea.filePanel, 1),
          TouchKey(NavKey.b),
          TouchKey(NavKey.y),
        ]);
      },
    );
  });

  group('FilePanelView overflow protection at 150% scale', () {
    FilePanel manyRows() => FilePanel(
      roots: const ['/home/user'],
      path: '/home/user/very/deep/nested/folder/path/for/overflow/checking',
      folders: [for (var i = 0; i < 12; i++) '/home/user/Folder $i'],
      selected: 5,
    );

    for (final (label, size, language) in const [
      ('1280x720 EN 150%', Size(1280, 720), 'en'),
      ('1280x720 FR 150%', Size(1280, 720), 'fr'),
      ('1920x1080 EN 150%', Size(1920, 1080), 'en'),
    ]) {
      testWidgets('zero overflow inside SettingsPage at $label', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            child: _wrap(
              uiScale: 1.5,
              language: language,
              child: SettingsPage(
                preview: (
                  nav: const SettingsNavState(),
                  view: SettingsView(
                    guideBinding: Binding.guideButton(),
                    gamepadCount: 0,
                  ),
                  settings: const Settings(uiScale: 1.5),
                  browser: manyRows(),
                  library: null,
                  playTimes: null,
                  connections: null,
                  wifiPage: null,
                  installed: null,
                  health: null,
                  status: SettingsBarStatus(
                    now: () => DateTime(2026, 12, 30, 16),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(FilePanelView), findsOneWidget);
      });
    }
  });
}
