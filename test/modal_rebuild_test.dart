import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/close_game_dialog.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/overlay/presentation/switch_game_dialog.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/session_switch/presentation/session_switch_dialog.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester tester, Widget dialog) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(
          const Settings(statusBar: StatusBarSettings(showClock: false)),
        ),
        assetsRootProvider.overrideWithValue('/unused'),
        themeProvider.overrideWithValue(LauncherTheme(accent: Colors.cyan)),
        guideApplicationIdProvider.overrideWithValue('local:a'),
        switchCandidatesProvider.overrideWithValue(const []),
        launchHistoryStoreProvider.overrideWithValue(
          MemoryLaunchHistoryStore.records(const []),
        ),
        clockProvider.overrideWithValue(() => DateTime(2026)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: LauncherScopeHost(child: dialog)),
      ),
    );
    return container;
  }

  /// Rebuilt widget types while [change] is applied.
  Future<Set<Type>> rebuiltBy(
    WidgetTester tester,
    void Function() change, [
    Duration elapsed = const Duration(milliseconds: 50),
  ]) async {
    final rebuilt = <Type>{};
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    try {
      change();
      await tester.pump(elapsed);
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    return rebuilt;
  }

  List<String> highlighted(WidgetTester tester) => [
    for (final item in tester.widgetList(
      find.byWidgetPredicate(
        (w) => w is ModalMenuItem || w is ConsoleActionRow,
      ),
    ))
      if (item
          case ModalMenuItem(highlighted: true, :final label) ||
              ConsoleActionRow(focused: true, :final label))
        label,
  ];

  Future<void> expectRowsOnly(
    WidgetTester tester,
    void Function() move, {
    required String from,
    required String to,
  }) async {
    // The focus frame pulses forever: no pumpAndSettle.
    await tester.pump(const Duration(seconds: 1));
    expect(highlighted(tester), [from]);
    final rebuilt = await rebuiltBy(tester, move);
    expect(rebuilt, isNot(contains(ModalPanel)));
    expect(rebuilt, isNot(contains(ModalHeader)));
    expect(rebuilt.intersection({ModalMenuItem, ConsoleActionRow}), isNotEmpty);
    expect(highlighted(tester), [to]);
  }

  Future<void> expectModal(
    WidgetTester tester,
    Widget dialog, {
    required LauncherModal open,
    required LauncherModal moved,
    required String from,
    required String to,
  }) async {
    final container = await pump(tester, dialog);
    final modal = container.read(modalProvider.notifier)..show(open);
    await tester.pump();
    await expectRowsOnly(tester, () => modal.show(moved), from: from, to: to);
  }

  testWidgets('Power menu', (tester) async {
    await expectModal(
      tester,
      const PowerMenu(),
      open: const PowerMenuState(),
      moved: const PowerMenuState(PowerAction.restart),
      from: 'Sleep',
      to: 'Restart',
    );
  });

  testWidgets('Power confirmation', (tester) async {
    const state = PowerConfirmState(PowerAction.restart);
    await expectModal(
      tester,
      const PowerConfirmDialog(),
      open: state,
      moved: state.moved(1),
      from: 'Cancel',
      to: 'Yes, restart',
    );
  });

  testWidgets('Options menu', (tester) async {
    final state = OptionsMenuState(node: _app('a'), canClose: true);
    await expectModal(
      tester,
      const OptionsMenu(),
      open: state,
      moved: state.moved(1),
      from: 'Play',
      to: 'Game profile (performance & graphics)',
    );
  });

  testWidgets('session switch', (tester) async {
    final state = SessionSwitchState(running: _app('a'), target: _app('b'));
    await expectModal(
      tester,
      const SessionSwitchDialog(),
      open: state,
      moved: state.moved(1),
      from: 'Cancel',
      to: 'Close and start',
    );
  });

  testWidgets('close game', (tester) async {
    await expectModal(
      tester,
      const CloseGameDialog(),
      open: const CloseGameState(),
      moved: const CloseGameState().moved(1),
      from: 'Cancel',
      to: 'Close game',
    );
  });

  testWidgets('switch game', (tester) async {
    final state = SwitchGameState([_app('a'), _app('b')]);
    await expectModal(
      tester,
      const SwitchGameDialog(),
      open: state,
      moved: state.moved(1),
      from: 'a',
      to: 'b',
    );
  });

  testWidgets('Guide menu', (tester) async {
    final container = await pump(tester, const OverlayMenu(appTitle: 'a'));
    final overlay = container.read(overlayProvider.notifier)..show();
    await tester.pump();
    await expectRowsOnly(
      tester,
      () => overlay.show(OverlayChoice.home),
      from: 'Resume',
      to: 'Return to launcher',
    );

    // The periodic tick only refreshes the status line.
    final ticked = await rebuiltBy(tester, () {}, const Duration(seconds: 30));
    expect(ticked, isNot(contains(OverlayMenu)));
    expect(ticked, isNot(contains(ModalPanel)));
    expect(ticked, isNot(contains(ModalHeader)));
  });
}

CatalogApplication _app(String id) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: id,
  title: id,
  source: const CatalogSource(kind: CatalogSourceKind.manual),
  launchSpec: const ApplicationLaunchSpec(executable: '/usr/bin/true'),
);
