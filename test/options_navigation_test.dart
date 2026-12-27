import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/input/navigation_input_region.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

import 'support/lifecycle_fakes.dart';

/// Records the persisted snapshots instead of touching config.toml.
class _Config extends ConfigNotifier {
  final saved = <LauncherConfig>[];

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(),
    sections: const [
      MenuSection(
        name: 'Apps',
        entries: [
          MenuEntry(id: 'one', title: 'One', exec: 'one'),
          MenuEntry(id: 'two', title: 'Two', exec: 'two'),
        ],
      ),
    ],
  );

  @override
  Future<void> saveSettings(Settings newSettings) async {
    final next = LauncherConfig(
      settings: newSettings,
      sections: state.value?.sections ?? const [],
    );
    saved.add(next);
    state = AsyncData(next);
  }
}

void main() {
  Future<(ProviderContainer, _Config, ManualInputService)> setUpShell({
    AppController? controller,
  }) async {
    final input = ManualInputService();
    await input.start([]);
    final recorder = _Config();
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(() => recorder),
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        lifecycleSnapshotProvider.overrideWithValue(
          AsyncData(controller?.snapshot),
        ),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    addTearDown(() {
      container.dispose();
      input.dispose();
      controller?.dispose();
    });
    // The catalogue is asynchronous: let the fake config land before navigating.
    await container.read(configProvider.future);
    return (container, recorder, input);
  }

  testWidgets('the keyboard maps X and Y to the gamepad buttons', (
    tester,
  ) async {
    final seen = <NavKey>[];
    await tester.pumpWidget(
      MaterialApp(
        home: NavigationInputRegion(
          onNavigate: seen.add,
          child: const SizedBox.expand(),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    expect(seen, [NavKey.x, NavKey.y]);
  });

  test('X opens the tile Options and B closes it', () async {
    final (container, _, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.x);
    final opened = container.read(optionsMenuProvider);
    expect(opened?.node.id, 'local:one');
    expect(opened?.selected, OptionsRow.play);
    expect(opened?.canClose, isFalse);

    for (final row in [
      OptionsRow.configure,
      OptionsRow.favorite,
      OptionsRow.details,
    ]) {
      shell.navigate(NavKey.down);
      expect(container.read(optionsMenuProvider)?.selected, row);
    }

    shell.navigate(NavKey.down);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.remove);

    shell.navigate(NavKey.b);
    expect(container.read(optionsMenuProvider), isNull);
  });

  test('X on the dock does nothing', () async {
    final (container, _, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.down); // tiles → dock
    shell.navigate(NavKey.x);
    expect(container.read(optionsMenuProvider), isNull);
  });

  test('Remove from the list hides the tile and persists it', () async {
    final (container, recorder, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.x);
    for (var i = 0; i < 4; i++) {
      shell.navigate(NavKey.down);
    }
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.remove);
    shell.navigate(NavKey.a);
    await pumpEventQueue();

    expect(recorder.saved, hasLength(1));
    expect(recorder.saved.single.settings.home.hiddenEntryIds, {'local:one'});
    expect(container.read(optionsMenuProvider), isNull);
    // The catalogue recomputes without the removed tile.
    final ids = [
      for (final section in container.read(sectionsProvider))
        for (final node in section.entries) node.id,
    ];
    expect(ids, ['local:two']);
  });

  test('Favourite pins the tile, then unpins it, and the menu stays', () async {
    final (container, recorder, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.x);
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(container.read(favoriteEntryIdsProvider), {'local:one'});
    expect(container.read(optionsMenuProvider), isNotNull);

    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(container.read(favoriteEntryIdsProvider), isEmpty);
    expect(recorder.saved, hasLength(2));
  });

  test('Game profile opens the configuration of that very tile', () async {
    final (container, _, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.right);
    shell.navigate(NavKey.x);
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(container.read(optionsMenuProvider), isNull);
    expect(container.read(shellControllerProvider), ShellMode.gameConfig);
    expect(container.read(gameConfigNavProvider).mode.game?.id, 'local:two');
  });

  test('Play resumes the retained session, as A on its tile', () async {
    const session = CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: 'two',
      source: CatalogSource(kind: CatalogSourceKind.manual),
      title: 'Two',
      launchSpec: ApplicationLaunchSpec(executable: 'two'),
    );
    final controller = _RetainedController(session: session);
    final (container, _, _) = await setUpShell(controller: controller);
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.x);
    shell.navigate(NavKey.a);
    expect(controller.resumeCalls, 1);
    expect(container.read(optionsMenuProvider), isNull);

    // Another application asks before closing it.
    shell.navigate(NavKey.right);
    shell.navigate(NavKey.x);
    shell.navigate(NavKey.a);
    expect(container.read(modalProvider), isA<SessionSwitchState>());
  });

  test('the details panel is read-only and B returns to the rows', () async {
    final (container, _, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.x);
    for (var i = 0; i < 3; i++) {
      shell.navigate(NavKey.down);
    }
    shell.navigate(NavKey.a); // Technical details
    expect(container.read(optionsMenuProvider)?.detailsVisible, isTrue);
    // The selection cannot move inside the panel.
    shell.navigate(NavKey.down);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.details);
    shell.navigate(NavKey.b);
    expect(container.read(optionsMenuProvider)?.detailsVisible, isFalse);
    expect(container.read(optionsMenuProvider), isNotNull);
  });

  test('X follows the cursor while a session is retained', () async {
    const session = CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: 'two',
      source: CatalogSource(kind: CatalogSourceKind.manual),
      title: 'Two',
      launchSpec: ApplicationLaunchSpec(executable: 'two'),
    );
    final controller = _RetainedController(session: session);
    final (container, _, _) = await setUpShell(controller: controller);
    final shell = container.read(shellControllerProvider.notifier);

    // The session leads the row under the cursor: it can be closed from here.
    shell.navigate(NavKey.x);
    var opened = container.read(optionsMenuProvider);
    expect(opened?.node.id, 'local:two');
    expect(opened?.canClose, isTrue);

    // A now drives the modal: moving to Details opens details instead of resuming.
    for (var i = 0; i < 3; i++) {
      shell.navigate(NavKey.down);
    }
    shell.navigate(NavKey.a);
    expect(container.read(optionsMenuProvider)?.detailsVisible, isTrue);
    expect(controller.resumeCalls, 0);
    shell.navigate(NavKey.a); // back to the rows

    shell.navigate(NavKey.down); // Remove
    shell.navigate(NavKey.down); // Close software
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.close);
    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(controller.closeCalls, 1);
    expect(container.read(optionsMenuProvider), isNull);

    // Another tile: its Options cannot close the session.
    shell.navigate(NavKey.right);
    shell.navigate(NavKey.x);
    opened = container.read(optionsMenuProvider);
    expect(opened?.node.id, 'local:one');
    expect(opened?.canClose, isFalse);
  });
}

class _RetainedController extends AppController {
  _RetainedController({this.session})
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  /// The application kept at the launcher; null keeps the historical
  /// snapshot-only fake, where the cursor's tile is the running one.
  final CatalogApplication? session;

  int resumeCalls = 0;
  int closeCalls = 0;

  @override
  AppInstance? get active {
    final session = this.session;
    if (session == null) return null;
    return pausedInstance(session);
  }

  @override
  GuideSessionState get guideState => GuideSessionState.retained;

  @override
  bool get guideSessionActive => true;

  @override
  LifecycleState get state => LifecycleState.running;

  @override
  LifecycleSnapshot get snapshot => FollowedSession(
    state: LifecycleState.running,
    applicationId: session?.id ?? 'local:one',
    title: session?.title ?? 'One',
    guideState: GuideSessionState.retained,
  );

  @override
  Future<void> returnToSession() async => resumeCalls++;

  @override
  Future<bool> closeActive() async {
    closeCalls++;
    return true;
  }
}
