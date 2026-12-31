// Settings › Applications › <App> › Artwork sub-page: Cover, Background image,
// Game ID (and Choose a local image… for manual apps) opened from
// ApplicationSubPage and CatalogApplicationSubPage, returning to the parent on B.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/artwork_sub_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _TestCatalogApp implements CatalogApplication {
  const _TestCatalogApp({
    required this.id,
    required this.title,
    required this.source,
    required this.launchSpec,
  });

  @override
  final String id;
  @override
  final String title;
  @override
  String? get subtitle => null;
  @override
  String? get badge => null;
  @override
  Uri? get artwork => null;
  @override
  final CatalogSource source;
  @override
  final ApplicationLaunchSpec launchSpec;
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
''';

class _Harness {
  _Harness(this.container, this.shell);

  final ProviderContainer container;
  final ShellController shell;

  SettingsNavState get nav => container.read(settingsNavProvider);
  SettingsNavNotifier get notifier =>
      container.read(settingsNavProvider.notifier);

  Future<void> press(List<NavKey> keys) async {
    for (final key in keys) {
      shell.navigate(key);
      await pumpEventQueue();
    }
  }

  Future<void> openCategory(String title) async {
    while (nav.category.title != title) {
      final before = nav.categoryIndex;
      await press([NavKey.down]);
      expect(nav.categoryIndex, greaterThan(before), reason: title);
    }
    await press([NavKey.right]);
  }
}

Future<_Harness> _harness({
  String config = _config,
  List<CatalogApplication> detected = const [],
  Map<String, GameMetadata> metadata = const {},
}) async {
  final dir = Directory.systemTemp.createTempSync('artwork_sub_page');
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
      if (detected.isNotEmpty)
        detectedApplicationsProvider.overrideWithValue(detected),
      gameMetadataStoreProvider.overrideWithValue(
        MemoryGameMetadataStore(metadata),
      ),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      compositorWarningProvider.overrideWithValue(null),
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  await container.read(gameMetadataProvider.future);
  final subscription = container.listen(settingsNavProvider, (_, _) {});
  addTearDown(subscription.close);
  final shell = container.read(shellControllerProvider.notifier);
  shell.openSettings();
  return _Harness(container, shell);
}

void main() {
  test('opens ArtworkSubPage from ApplicationSubPage, walks 4 rows, opens '
      'local image picker on row 3, and returns to parent on B', () async {
    final h = await _harness();
    await h.openCategory('Applications');
    await h.press([NavKey.down, NavKey.a]);
    expect(h.nav.subPage, const ApplicationSubPage('one', 1));

    final imageRow = ApplicationField.image.index;
    h.notifier.moveTo(imageRow);
    expect(h.nav.rowIndex, imageRow);

    await h.press([NavKey.a]);
    expect(
      h.nav.subPage,
      ArtworkSubPage(
        target: ArtworkSearchTarget(
          catalogId: manualCatalogId('one'),
          title: 'One',
          manualEntryId: 'one',
        ),
        canBrowseLocal: true,
        parent: const ApplicationSubPage('one', 1),
        returnRow: imageRow,
      ),
    );
    expect(h.nav.rowIndex, 0);

    // Hints on row 0 without custom cover: A Choose, B Back (no Y).
    final hints0 = h.container.read(settingsHintsProvider);
    expect(hints0.map((e) => (e.button, e.label)).toList(), [
      ('A', 'Choose'),
      ('B', 'Back'),
    ]);

    // Walk the 4 rows [0, 1, 2, 3] and clamp at boundaries.
    expect(h.notifier.up(), isFalse);
    expect(h.nav.rowIndex, 0);
    expect(h.notifier.down(), isTrue);
    expect(h.nav.rowIndex, 1);
    expect(h.notifier.down(), isTrue);
    expect(h.nav.rowIndex, 2);
    expect(h.notifier.down(), isTrue);
    expect(h.nav.rowIndex, 3);
    expect(h.notifier.down(), isFalse);
    expect(h.nav.rowIndex, 3);

    // Hints on row 3 (Choose a local image…): A Choose, B Back.
    final hints3 = h.container.read(settingsHintsProvider);
    expect(hints3.map((e) => (e.button, e.label)).toList(), [
      ('A', 'Choose'),
      ('B', 'Back'),
    ]);

    // Pressing A on row 3 opens the local image file picker for 'one'.
    await h.press([NavKey.a]);
    final panel = h.container.read(filePanelProvider);
    expect(panel, isNotNull);
    expect(panel!.picker, FolderPicker.applicationImage);
    expect(panel.target, 'one');
    h.container.read(filePanelProvider.notifier).hide();
    await pumpEventQueue();

    expect(h.notifier.up(), isTrue);
    expect(h.nav.rowIndex, 2);
    expect(h.notifier.up(), isTrue);
    expect(h.nav.rowIndex, 1);
    expect(h.notifier.up(), isTrue);
    expect(h.nav.rowIndex, 0);

    // Pressing B returns to ApplicationSubPage on the image row.
    await h.press([NavKey.b]);
    expect(h.nav.subPage, const ApplicationSubPage('one', 1));
    expect(h.nav.rowIndex, imageRow);
  });

  test('opens ArtworkSubPage from CatalogApplicationSubPage, walks 2 rows, '
      'and returns to parent on B', () async {
    const steamApp = _TestCatalogApp(
      id: 'steam:123',
      title: 'Prey',
      source: CatalogSource(kind: CatalogSourceKind.steam),
      launchSpec: ApplicationLaunchSpec(
        executable: 'steam',
        arguments: ['-applaunch', '123'],
      ),
    );
    final h = await _harness(
      detected: const [steamApp],
      metadata: const {
        'steam:123': GameMetadata(title: 'Prey', heroPath: '/cache/hero.jpg'),
      },
    );

    await h.openCategory('Applications');
    // Row 0: Add, Row 1: manual 'one', Row 2: detected 'steam:123'.
    h.notifier.moveTo(2);
    await h.press([NavKey.a]);
    expect(h.nav.subPage, const CatalogApplicationSubPage('steam:123', 2));
    expect(h.nav.rowIndex, CatalogAppField.launch.index);

    // Move to the Game info / cover row.
    h.notifier.moveTo(CatalogAppField.cover.index);
    await h.press([NavKey.a]);
    expect(
      h.nav.subPage,
      ArtworkSubPage(
        target: const ArtworkSearchTarget(
          catalogId: 'steam:123',
          title: 'Prey',
        ),
        canBrowseLocal: false,
        parent: const CatalogApplicationSubPage('steam:123', 2),
        returnRow: CatalogAppField.cover.index,
      ),
    );
    expect(h.nav.rowIndex, 0);

    // Move to row 1 (Background image) where heroPath is present -> Y Clear hint.
    await h.press([NavKey.down]);
    expect(h.nav.rowIndex, 1);
    final hints1 = h.container.read(settingsHintsProvider);
    expect(hints1.map((e) => (e.button, e.label)).toList(), [
      ('A', 'Choose'),
      ('Y', 'Clear'),
      ('B', 'Back'),
    ]);

    // Pressing B returns to CatalogApplicationSubPage on the cover row.
    await h.press([NavKey.b]);
    expect(h.nav.subPage, const CatalogApplicationSubPage('steam:123', 2));
    expect(h.nav.rowIndex, CatalogAppField.cover.index);
  });

  testWidgets('ArtworkSubPageView renders Cover and Background image rows', (
    tester,
  ) async {
    const target = ArtworkSearchTarget(catalogId: 'steam:123', title: 'Prey');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gameMetadataStoreProvider.overrideWithValue(
            MemoryGameMetadataStore(const {
              'steam:123': GameMetadata(
                title: 'Prey',
                heroPath: '/cache/hero.jpg',
              ),
            }),
          ),
        ],
        child: MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: Colors.cyan),
            strings: const AppStrings('en'),
            assetsRoot: '',
            child: const LauncherStyleScope.settings(
              child: Material(
                child: ArtworkSubPageView(
                  target: target,
                  canBrowseLocal: false,
                  settings: Settings(),
                  fixedNav: SettingsNavState(
                    cursor: ContentCursor(
                      0,
                      subPage: ArtworkSubPage(
                        target: target,
                        canBrowseLocal: false,
                        parent: CatalogApplicationSubPage('steam:123', 2),
                        returnRow: 0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Artwork'), findsOneWidget);
    expect(find.text('Cover'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('Background image'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
    expect(find.text('Choose a local image…'), findsNothing);
  });

  testWidgets('ArtworkSubPageView renders Choose a local image… when '
      'canBrowseLocal is true', (tester) async {
    final target = ArtworkSearchTarget(
      catalogId: manualCatalogId('one'),
      title: 'One',
      manualEntryId: 'one',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gameMetadataStoreProvider.overrideWithValue(
            MemoryGameMetadataStore(),
          ),
        ],
        child: MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: Colors.cyan),
            strings: const AppStrings('en'),
            assetsRoot: '',
            child: LauncherStyleScope.settings(
              child: Material(
                child: ArtworkSubPageView(
                  target: target,
                  canBrowseLocal: true,
                  settings: const Settings(),
                  fixedNav: SettingsNavState(
                    cursor: ContentCursor(
                      3,
                      subPage: ArtworkSubPage(
                        target: target,
                        canBrowseLocal: true,
                        parent: const ApplicationSubPage('one', 1),
                        returnRow: 0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Choose a local image…'), findsOneWidget);
  });
}
