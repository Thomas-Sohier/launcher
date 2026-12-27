import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

import 'support/lifecycle_fakes.dart';

CatalogApplication _app(String id) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: id,
  source: const CatalogSource(kind: CatalogSourceKind.manual),
  title: id,
  launchSpec: ApplicationLaunchSpec(executable: id),
);

final _running = _app('running');
final _catalogue = [_running, _app('a'), _app('b'), _app('c'), _app('d')];

class _Power implements PowerPort {
  final actions = <PowerAction>[];
  bool fail = false;

  @override
  Future<void> execute(PowerAction action) async {
    actions.add(action);
    if (fail) throw const PowerExecutionException(PowerAction.sleep, 'denied');
  }
}

/// A paused game under an open Guide menu.
class _Paused extends AppController {
  _Paused({this.closeFails = false})
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final bool closeFails;

  /// The session could not be kept at the launcher.
  bool retainFails = false;
  final calls = <String>[];
  bool _closed = false;
  bool _retained = false;
  final _signals = StreamController<ControllerSignal>.broadcast();

  @override
  Stream<ControllerSignal> get onSignal => _signals.stream;

  @override
  AppInstance? get active => _closed ? null : pausedInstance(_running);
  @override
  bool get hasActive => !_closed;
  @override
  GuideSessionState get guideState => _closed
      ? GuideSessionState.closed
      : _retained
      ? GuideSessionState.retained
      : GuideSessionState.open;
  @override
  LifecycleState get state => LifecycleState.paused;
  @override
  LifecycleSnapshot get snapshot => FollowedSession(
    state: LifecycleState.paused,
    applicationId: _running.id,
    title: _running.title,
    guideState: GuideSessionState.open,
  );
  @override
  Future<void> returnToSession() async => calls.add('resume');
  @override
  Future<void> retainSessionAtLauncher() async {
    calls.add('retain');
    if (retainFails) return;
    _retained = true;
    _signals.add(ControllerSignal.home);
  }

  @override
  Future<bool> openQuickMenu() async {
    calls.add('openQuickMenu');
    return true;
  }

  @override
  Future<bool> closeActive() async {
    calls.add('close');
    if (!closeFails) _closed = true;
    return !closeFails;
  }

  @override
  Future<void> launch(CatalogApplication entry) async =>
      calls.add('launch ${entry.id}');
}

void main() {
  late _Paused controller;
  late _Power power;
  late ProviderContainer c;
  late ShellController shell;

  Future<void> setUpGuide({
    List<String> history = const [
      'local:running',
      'local:a',
      'local:gone',
      'local:b',
      'local:c',
      'local:d',
    ],
    bool closeFails = false,
  }) async {
    final input = ManualInputService();
    await input.start([]);
    controller = _Paused(closeFails: closeFails);
    power = _Power();
    c = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        lifecycleSnapshotProvider.overrideWithValue(
          AsyncData(controller.snapshot),
        ),
        compositorWarningProvider.overrideWithValue(null),
        powerPortProvider.overrideWithValue(power),
        launchHistoryStoreProvider.overrideWithValue(
          MemoryLaunchHistoryStore(history),
        ),
        catalogApplicationsProvider.overrideWithValue(_catalogue),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await input.dispose();
    });
    shell = c.read(shellControllerProvider.notifier);
    await c.read(launchHistoryProvider.future);
    c.read(overlayProvider.notifier).show();
  }

  OverlayChoice? row() => c.read(overlayProvider);
  LauncherModal? modal() => c.read(modalProvider);

  Future<void> press(NavKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      shell.navigate(key);
      await pumpEventQueue();
    }
  }

  Future<void> select(OverlayChoice choice) async {
    c.read(overlayProvider.notifier).show(choice);
    await press(NavKey.a);
  }

  test('rows in order, wrapping at both ends', () async {
    await setUpGuide();
    final seen = <OverlayChoice?>[];
    for (var i = 0; i < OverlayChoice.values.length; i++) {
      seen.add(row());
      await press(NavKey.down);
    }
    expect(seen, OverlayChoice.values);
    expect(row(), OverlayChoice.resume);
    await press(NavKey.up);
    expect(row(), OverlayChoice.quit);
  });

  test('switch game is hidden without another launched game', () async {
    await setUpGuide(history: ['local:running', 'local:gone']);
    expect(c.read(overlayChoicesProvider), [
      for (final choice in OverlayChoice.values)
        if (choice != OverlayChoice.switchGame) choice,
    ]);
    await press(NavKey.down, 2);
    expect(row(), OverlayChoice.gameProfile);
  });

  test(
    'candidates: three latest, still installed, not the running one',
    () async {
      await setUpGuide();
      expect(c.read(switchCandidatesProvider).map((a) => a.id), [
        'local:a',
        'local:b',
        'local:c',
      ]);
    },
  );

  test('resume, B and return to launcher', () async {
    await setUpGuide();
    await press(NavKey.a);
    await press(NavKey.b);
    await select(OverlayChoice.home);
    expect(controller.calls, ['resume', 'resume', 'retain']);
  });

  test('sleep keeps the menu open and the game paused', () async {
    await setUpGuide();
    await select(OverlayChoice.sleep);
    expect(power.actions, [PowerAction.sleep]);
    expect(row(), OverlayChoice.sleep);
    expect(controller.calls, isEmpty);
    expect(c.read(toastProvider), isNull);
  });

  test('a refused sleep says so', () async {
    await setUpGuide();
    power.fail = true;
    await select(OverlayChoice.sleep);
    expect(c.read(toastProvider)?.severity, ToastSeverity.error);
    expect(c.read(toastProvider)?.message, contains('denied'));
    expect(row(), OverlayChoice.sleep);
  });

  test('close game asks first, cancel being the default', () async {
    await setUpGuide();
    await select(OverlayChoice.quit);
    expect(modal(), const CloseGameState());
    await press(NavKey.a); // double press: Cancel
    expect(modal(), isNull);

    await press(NavKey.a);
    await press(NavKey.b);
    expect(modal(), isNull);
    expect(row(), OverlayChoice.quit);
    expect(controller.calls, isEmpty);

    await press(NavKey.a);
    await press(NavKey.down);
    await press(NavKey.a);
    expect(controller.calls, ['close']);
    expect(modal(), isNull);
  });

  test('switch game: list, confirmation, B back step by step', () async {
    await setUpGuide();
    await select(OverlayChoice.switchGame);
    await press(NavKey.down);
    expect((modal()! as SwitchGameState).target.id, 'local:b');
    await press(NavKey.a);
    final prompt = modal()! as SessionSwitchState;
    expect(prompt.running.id, 'local:running');
    expect(prompt.target.id, 'local:b');
    expect(prompt.selected, SessionSwitchChoice.cancel);

    await press(NavKey.a); // Cancel: back to the list, same row
    expect((modal()! as SwitchGameState).selected, 1);
    await press(NavKey.a);
    await press(NavKey.b);
    expect((modal()! as SwitchGameState).selected, 1);
    await press(NavKey.b);
    expect(modal(), isNull);
    expect(row(), OverlayChoice.switchGame);
    expect(controller.calls, isEmpty);
  });

  test('switch game closes the running game, then launches', () async {
    await setUpGuide();
    await select(OverlayChoice.switchGame);
    await press(NavKey.a);
    await press(NavKey.down);
    await press(NavKey.a);
    expect(controller.calls, ['close', 'launch local:a']);
    expect(modal(), isNull);
  });

  test('a failed close launches nothing and says so', () async {
    await setUpGuide(closeFails: true);
    await select(OverlayChoice.switchGame);
    await press(NavKey.a);
    await press(NavKey.down);
    await press(NavKey.a);
    expect(controller.calls, ['close']);
    expect(c.read(toastProvider)?.severity, ToastSeverity.error);
  });

  for (final (name, open) in [
    ('the game profile row', NavKey.a),
    ('Y', NavKey.y),
  ]) {
    test('$name opens the configuration of the running game', () async {
      await setUpGuide();
      c.read(overlayProvider.notifier).show(OverlayChoice.gameProfile);
      await press(open);
      // The game stays paused at the launcher, the page is its own.
      expect(controller.calls, ['retain']);
      expect(c.read(shellControllerProvider), ShellMode.gameConfig);
      expect(c.read(gameConfigNavProvider).mode.game?.id, _running.id);
      expect(row(), isNull);
      await press(NavKey.b);
      expect(c.read(shellControllerProvider), ShellMode.home);
    });
  }

  test('a session that cannot be kept opens no configuration', () async {
    await setUpGuide();
    controller.retainFails = true;
    await press(NavKey.y);
    expect(c.read(shellControllerProvider), ShellMode.home);
  });

  test(
    'the quick-menu button opens the game profile above the Guide',
    () async {
      await setUpGuide();
      c.read(overlayProvider.notifier).show(OverlayChoice.gameProfile);
      await press(NavKey.quickMenu);
      expect(c.read(quickMenuProvider), QuickRow.performance);
      expect(row(), OverlayChoice.gameProfile);
      await press(NavKey.b);
      expect(modal(), isNull);
      expect(row(), OverlayChoice.gameProfile);
      // The window and the isolation belong to the Guide: untouched.
      expect(controller.calls, isEmpty);
    },
  );

  test('touch selects a row, then activates it', () async {
    await setUpGuide();
    const quit = TouchItem(TouchArea.choice, OverlayChoice.quit);
    shell.touch(quit);
    expect(row(), OverlayChoice.quit);
    shell.touch(quit);
    expect(modal(), const CloseGameState());
    const close = TouchItem(TouchArea.choice, CloseGameChoice.close);
    shell.touch(close);
    shell.touch(close);
    await pumpEventQueue();
    expect(controller.calls, ['close']);
  });

  test('touch picks a game in the switch list', () async {
    await setUpGuide();
    await select(OverlayChoice.switchGame);
    const third = TouchItem(TouchArea.choice, 2);
    shell.touch(third);
    expect((modal()! as SwitchGameState).selected, 2);
    shell.touch(third);
    expect((modal()! as SessionSwitchState).target.id, 'local:c');
  });
}
