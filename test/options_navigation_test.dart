import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/input/navigation_input_region.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/shell_controller.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';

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
        moonlightCatalogProvider.overrideWith((ref) async => const []),
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        swayWarningProvider.overrideWithValue(null),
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
    expect(opened?.selected, OptionsRow.details);
    expect(opened?.canClose, isFalse);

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
    shell.navigate(NavKey.down);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.remove);
    shell.navigate(NavKey.a);
    await pumpEventQueue();

    expect(recorder.saved, hasLength(1));
    expect(recorder.saved.single.settings.hiddenEntryIds, {'local:one'});
    expect(container.read(optionsMenuProvider), isNull);
    // The catalogue recomputes without the removed tile.
    final ids = [
      for (final section in container.read(sectionsProvider))
        for (final node in section.entries) node.id,
    ];
    expect(ids, ['local:two']);
  });

  test('the details panel is read-only and B returns to the rows', () async {
    final (container, _, _) = await setUpShell();
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.x);
    shell.navigate(NavKey.a); // Informations
    expect(container.read(optionsMenuProvider)?.detailsVisible, isTrue);
    // The selection cannot move inside the panel.
    shell.navigate(NavKey.down);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.details);
    shell.navigate(NavKey.b);
    expect(container.read(optionsMenuProvider)?.detailsVisible, isFalse);
    expect(container.read(optionsMenuProvider), isNotNull);
  });

  test(
    'a retained session keeps A for resuming but lets X open Options',
    () async {
      final controller = _RetainedController();
      final (container, _, _) = await setUpShell(controller: controller);
      final shell = container.read(shellControllerProvider.notifier);

      shell.navigate(NavKey.a);
      expect(controller.resumeCalls, 1);

      shell.navigate(NavKey.x);
      final opened = container.read(optionsMenuProvider);
      expect(opened?.node.id, 'local:one');
      // The tile is the running application, so it can be closed from here.
      expect(opened?.canClose, isTrue);

      // A now drives the modal: it opens the details instead of resuming.
      shell.navigate(NavKey.a);
      expect(container.read(optionsMenuProvider)?.detailsVisible, isTrue);
      expect(controller.resumeCalls, 1);
      shell.navigate(NavKey.a); // back to the rows

      shell.navigate(NavKey.down); // Remove
      shell.navigate(NavKey.down); // Close software
      expect(container.read(optionsMenuProvider)?.selected, OptionsRow.close);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(controller.closeCalls, 1);
      expect(container.read(optionsMenuProvider), isNull);
    },
  );

  test('X targets the retained session tile, not the hidden cursor', () async {
    const session = CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: 'two',
      source: CatalogSource(kind: CatalogSourceKind.local),
      title: 'Two',
      launchSpec: ApplicationLaunchSpec(executable: 'two'),
    );
    final controller = _RetainedController(session: session);
    final (container, _, _) = await setUpShell(controller: controller);
    // The focus underneath sits on the dock; the session tile holds the
    // visible cursor, so X is about it.
    container.read(focusProvider.notifier).down();

    container.read(shellControllerProvider.notifier).navigate(NavKey.x);

    final opened = container.read(optionsMenuProvider);
    expect(opened?.node.id, 'local:two');
    expect(opened?.canClose, isTrue);
  });
}

class _RetainedController extends AppController {
  _RetainedController({this.session})
    : super(
        sway: _NoopSway(),
        options: const LifecycleOptions(
          launcherWorkspace: 1,
          appWorkspace: 2,
          launcherAppId: 'fl_launcher',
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
    return AppInstance(
      entry: session,
      process: _NoProcess(),
      pid: 4242,
      pgid: 4242,
      workspace: 2,
      state: LifecycleState.paused,
    );
  }

  @override
  GuideSessionState get guideState => GuideSessionState.retained;

  @override
  bool get guideSessionActive => true;

  @override
  LifecycleState get state => LifecycleState.running;

  @override
  LifecycleSnapshot get snapshot => LifecycleSnapshot(
    state: LifecycleState.running,
    applicationId: session?.id ?? 'local:one',
    title: session?.title ?? 'One',
    guideState: GuideSessionState.retained,
  );

  @override
  Future<void> returnToSession() async => resumeCalls++;

  @override
  Future<void> closeActive() async => closeCalls++;
}

class _NoProcess implements ProcessHandle {
  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => Completer<int>().future;
}

class _NoopSway implements SwayPort {
  @override
  Stream<SwayWindowEvent> get onWindow => const Stream.empty();

  @override
  Future<Map<String, dynamic>> getTree() async => const {};

  @override
  Map<String, dynamic>? findWindowByPids(
    Map<String, dynamic> tree,
    Set<int> pids,
  ) => null;

  @override
  Future<bool> runCommand(String command) async => true;

  @override
  Future<void> close() async {}
}
