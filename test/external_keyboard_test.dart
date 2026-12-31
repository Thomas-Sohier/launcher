// External virtual keyboard mode: live keystroke injection over a running app,
// Quick Menu entry point, and clean Guide takeover.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/text_entry/application/key_injector_port.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/key_injector_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

import 'support/lifecycle_fakes.dart';

final _guideBinding = Binding(kind: BindingKind.simple, codes: const [316]);

class _RecordingKeyInjector implements KeyInjectorPort {
  _RecordingKeyInjector({this.available = true, this.failure});

  final bool available;
  final Exception? failure;
  final events = <Object>[];

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> typeCharacter(String character) async {
    if (failure case final error?) throw error;
    events.add(character);
  }

  @override
  Future<void> pressKey(SpecialKey key) async {
    if (failure case final error?) throw error;
    events.add(key);
  }

  @override
  Future<void> close() async {}
}

class _FakeLifecycle extends AppController {
  _FakeLifecycle()
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  int closeQuickMenuCalls = 0;
  int handleGuideCalls = 0;

  @override
  Future<void> closeQuickMenu() async {
    closeQuickMenuCalls++;
  }

  @override
  Future<void> handleGuide() async {
    handleGuideCalls++;
  }
}

Future<
  ({
    ProviderContainer container,
    ManualInputService input,
    _RecordingKeyInjector injector,
    _FakeLifecycle lifecycle,
  })
>
_pumpApp(
  WidgetTester tester, {
  bool injectorAvailable = true,
  String language = 'fr',
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  final input = ManualInputService();
  await input.start([_guideBinding]);
  final injector = _RecordingKeyInjector(available: injectorAvailable);
  final lifecycle = _FakeLifecycle();
  final container = ProviderContainer(
    overrides: [
      bootstrapProvider.overrideWith((ref) async {}),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(lifecycle),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      compositorWarningProvider.overrideWithValue(null),
      keyInjectorProvider.overrideWithValue(injector),
      settingsProvider.overrideWithValue(
        Settings(
          statusBar: const StatusBarSettings(showClock: false),
          language: language,
        ),
      ),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue(const []),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await lifecycle.dispose();
    await input.dispose();
  });

  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const LauncherApp()),
  );
  await tester.pumpAndSettle();
  return (
    container: container,
    input: input,
    injector: injector,
    lifecycle: lifecycle,
  );
}

void main() {
  testWidgets('external mode injects chars, space, backspace, arrows, enter', (
    tester,
  ) async {
    final env = await _pumpApp(tester);
    final shell = env.container.read(shellControllerProvider.notifier);
    var closed = 0;

    env.container
        .read(textEntryProvider.notifier)
        .openExternal(
          title: 'Clavier virtuel',
          injector: env.injector,
          onClose: () => closed++,
        );
    await tester.pumpAndSettle();

    expect(find.byType(VirtualKeyboard), findsOneWidget);
    expect(env.container.read(textEntryProvider)?.externalMode, isTrue);

    // AZERTY starts on 'a': A -> 'a', right + A -> 'z', Y -> space, X -> bs,
    // L -> left, R -> right, + -> enter + close.
    for (final key in [
      NavKey.a,
      NavKey.right,
      NavKey.a,
      NavKey.y,
      NavKey.x,
      NavKey.l,
      NavKey.r,
    ]) {
      shell.navigate(key);
    }
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider)?.keyboard.text, 'az');
    expect(env.injector.events, [
      'a',
      'z',
      SpecialKey.space,
      SpecialKey.backspace,
      SpecialKey.left,
      SpecialKey.right,
    ]);
    expect(closed, 0);

    shell.navigate(NavKey.plus);
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider), isNull);
    expect(find.byType(VirtualKeyboard), findsNothing);
    expect(env.injector.events.last, SpecialKey.enter);
    expect(closed, 1);
  });

  testWidgets('B cancels external mode without sending Escape', (tester) async {
    final env = await _pumpApp(tester);
    final shell = env.container.read(shellControllerProvider.notifier);
    var closed = 0;

    env.container
        .read(textEntryProvider.notifier)
        .openExternal(
          title: 'Clavier virtuel',
          injector: env.injector,
          onClose: () => closed++,
        );
    await tester.pumpAndSettle();

    // Backspace & arrows still inject even when the preview buffer is empty.
    shell
      ..navigate(NavKey.x)
      ..navigate(NavKey.l)
      ..navigate(NavKey.r)
      ..navigate(NavKey.b);
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider), isNull);
    expect(env.injector.events, [
      SpecialKey.backspace,
      SpecialKey.left,
      SpecialKey.right,
    ]);
    expect(env.injector.events, isNot(contains(SpecialKey.escape)));
    expect(closed, 1);
  });

  testWidgets('touch tap injects characters and OK submits in external mode', (
    tester,
  ) async {
    final env = await _pumpApp(tester);
    var closed = 0;

    env.container
        .read(textEntryProvider.notifier)
        .openExternal(
          title: 'Clavier virtuel',
          injector: env.injector,
          onClose: () => closed++,
        );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('e'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('OK'));
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider), isNull);
    expect(env.injector.events, ['e', SpecialKey.enter]);
    expect(closed, 1);
  });

  testWidgets('QuickMenu virtualKeyboard row opens external keyboard', (
    tester,
  ) async {
    final env = await _pumpApp(tester);
    final shell = env.container.read(shellControllerProvider.notifier);

    // Default QuickMenuState does NOT show virtualKeyboard (preserves goldens).
    expect(
      quickTabLines(
        quickTabSections(
          const QuickMenuState(),
          const QuickMachine(),
          subMenus: const {},
        ),
      ).expand((l) => l),
      isNot(contains(QuickRow.virtualKeyboard)),
    );

    // With canOpenExternalKeyboard: true, it appears and activates cleanly.
    env.container
        .read(modalProvider.notifier)
        .show(
          const QuickMenuState(
            selected: QuickRow.virtualKeyboard,
            canOpenExternalKeyboard: true,
          ),
        );
    await tester.pumpAndSettle();

    shell.navigate(NavKey.a);
    await tester.pumpAndSettle();

    // QuickMenu hidden without closing view 1; external keyboard is now open.
    expect(env.container.read(modalProvider), isNull);
    expect(env.lifecycle.closeQuickMenuCalls, 0);
    expect(env.container.read(textEntryProvider)?.externalMode, isTrue);

    // Closing the keyboard with B calls lifecycle.closeQuickMenu().
    shell.navigate(NavKey.b);
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider), isNull);
    expect(env.lifecycle.closeQuickMenuCalls, 1);
  });

  testWidgets(
    'Guide button dismisses external keyboard and calls handleGuide',
    (tester) async {
      final env = await _pumpApp(tester);
      var closed = 0;

      env.container
          .read(textEntryProvider.notifier)
          .openExternal(
            title: 'Clavier virtuel',
            injector: env.injector,
            onClose: () => closed++,
          );
      await tester.pumpAndSettle();

      env.input.sendBinding(_guideBinding);
      await tester.pumpAndSettle();

      expect(env.container.read(textEntryProvider), isNull);
      expect(closed, 0);
      expect(env.lifecycle.closeQuickMenuCalls, 0);
      expect(env.lifecycle.handleGuideCalls, 1);
    },
  );

  testWidgets('insertText injects multi-rune strings one rune at a time', (
    tester,
  ) async {
    final env = await _pumpApp(tester);
    final notifier = env.container.read(textEntryProvider.notifier);

    notifier.openExternal(title: 'Clavier virtuel', injector: env.injector);
    await tester.pumpAndSettle();

    notifier.insertText('aé€');
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider)?.keyboard.text, 'aé€');
    expect(env.injector.events, ['a', 'é', '€']);
  });

  testWidgets('swallows injector exceptions without uncaught async errors', (
    tester,
  ) async {
    final env = await _pumpApp(tester);
    final failing = _RecordingKeyInjector(
      failure: const KeyInjectionException('boom'),
    );
    final notifier = env.container.read(textEntryProvider.notifier);

    notifier.openExternal(title: 'Clavier virtuel', injector: failing);
    await tester.pumpAndSettle();

    notifier
      ..insertText('hi')
      ..space()
      ..backspace()
      ..moveCaret(-1)
      ..submit();
    await tester.pumpAndSettle();

    expect(env.container.read(textEntryProvider), isNull);
    expect(failing.events, isEmpty);
  });
}
