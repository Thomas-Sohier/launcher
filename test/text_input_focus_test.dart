// Automatic virtual keyboard popup driven by IBus text-field focus events.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/text_entry/application/ibus_text_input_monitor.dart';
import 'package:switch_launcher/src/features/text_entry/application/key_injector_port.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_input_focus_port.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/key_injector_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

import 'support/lifecycle_fakes.dart';

final _guideBinding = Binding(kind: BindingKind.simple, codes: const [316]);

class _FakeTextInputFocus implements TextInputFocusPort {
  final _controller = StreamController<bool>.broadcast();
  bool closed = false;

  void emit({required bool focused}) => _controller.add(focused);

  @override
  Stream<bool> get focusChanges => _controller.stream;

  @override
  Future<void> close() async {
    closed = true;
    await _controller.close();
  }
}

class _FakeKeyInjector implements KeyInjectorPort {
  _FakeKeyInjector({this.available = true});

  final bool available;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> typeCharacter(String character) async {}

  @override
  Future<void> pressKey(SpecialKey key) async {}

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

  int openQuickMenuCalls = 0;
  int closeQuickMenuCalls = 0;
  Completer<bool>? openBlocker;
  Completer<void>? closeBlocker;
  final events = <String>[];

  @override
  Future<bool> openQuickMenu() async {
    openQuickMenuCalls++;
    events.add('open:start');
    final blocker = openBlocker;
    if (blocker != null) {
      openBlocker = null;
      final ok = await blocker.future;
      events.add('open:end');
      return ok;
    }
    events.add('open:end');
    return true;
  }

  @override
  Future<void> closeQuickMenu() async {
    closeQuickMenuCalls++;
    events.add('close:start');
    final blocker = closeBlocker;
    if (blocker != null) {
      closeBlocker = null;
      await blocker.future;
    }
    events.add('close:end');
  }
}

Future<
  ({
    ProviderContainer container,
    _FakeTextInputFocus focus,
    _FakeLifecycle lifecycle,
    void Function(Duration) advanceClock,
  })
>
_pumpApp(
  WidgetTester tester, {
  required bool appOnScreen,
  bool injectorAvailable = true,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  var now = DateTime(2026, 1, 1, 12);
  final input = ManualInputService();
  await input.start([_guideBinding]);
  final focus = _FakeTextInputFocus();
  final injector = _FakeKeyInjector(available: injectorAvailable);
  final lifecycle = _FakeLifecycle();
  final container = ProviderContainer(
    overrides: [
      bootstrapProvider.overrideWith((ref) async {}),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(lifecycle),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      applicationOnScreenProvider.overrideWithValue(appOnScreen),
      compositorWarningProvider.overrideWithValue(null),
      keyInjectorProvider.overrideWithValue(injector),
      textInputFocusProvider.overrideWithValue(focus),
      clockProvider.overrideWithValue(() => now),
      settingsProvider.overrideWithValue(
        const Settings(statusBar: StatusBarSettings(showClock: false)),
      ),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue(const []),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await focus.close();
    await lifecycle.dispose();
    await input.dispose();
  });

  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const LauncherApp()),
  );
  await tester.pumpAndSettle();
  return (
    container: container,
    focus: focus,
    lifecycle: lifecycle,
    advanceClock: (Duration delta) => now = now.add(delta),
  );
}

void main() {
  group('parseIbusAddress', () {
    test('extracts unquoted and quoted IBUS_ADDRESS lines', () {
      const sample = '''
# This file is created by ibus-daemon, please do not modify it.
IBUS_ADDRESS=unix:abstract=/home/bazzite/.cache/ibus/dbus-abc123,guid=deadbeef
IBUS_DAEMON_PID=1234
''';
      expect(
        parseIbusAddress(sample),
        'unix:abstract=/home/bazzite/.cache/ibus/dbus-abc123,guid=deadbeef',
      );
    });

    test('supports export prefix and single/double quotes', () {
      expect(
        parseIbusAddress("export IBUS_ADDRESS='unix:path=/tmp/ibus.sock'\n"),
        'unix:path=/tmp/ibus.sock',
      );
      expect(
        parseIbusAddress('  IBUS_ADDRESS="unix:path=/run/user/1000/ibus"  '),
        'unix:path=/run/user/1000/ibus',
      );
    });

    test('returns null when missing, empty, or (null)', () {
      expect(parseIbusAddress('# only comments\nFOO=bar'), isNull);
      expect(parseIbusAddress('IBUS_ADDRESS='), isNull);
      expect(parseIbusAddress('IBUS_ADDRESS=(null)'), isNull);
    });
  });

  group('ibusDisplaySuffix', () {
    test('maps DISPLAY and WAYLAND_DISPLAY to ibus bus suffixes', () {
      expect(ibusDisplaySuffix({'DISPLAY': ':0'}), '-unix-0');
      expect(ibusDisplaySuffix({'DISPLAY': ':1.0'}), '-unix-1');
      expect(ibusDisplaySuffix({'DISPLAY': 'wayland-0'}), '-unix-wayland-0');
      expect(
        ibusDisplaySuffix({'WAYLAND_DISPLAY': 'wayland-1'}),
        '-unix-wayland-1',
      );
      expect(ibusDisplaySuffix({}), isNull);
    });
  });

  group('ShellController auto virtual keyboard on text input focus', () {
    testWidgets('opens external keyboard on focus=true and closes on false', (
      tester,
    ) async {
      final env = await _pumpApp(tester, appOnScreen: true);

      env.focus.emit(focused: true);
      await tester.pumpAndSettle();

      expect(env.lifecycle.openQuickMenuCalls, 1);
      expect(env.container.read(textEntryProvider)?.externalMode, isTrue);
      expect(find.byType(VirtualKeyboard), findsOneWidget);

      env.focus.emit(focused: false);
      await tester.pumpAndSettle();

      expect(env.container.read(textEntryProvider), isNull);
      expect(find.byType(VirtualKeyboard), findsNothing);
      expect(env.lifecycle.closeQuickMenuCalls, 1);
    });

    testWidgets(
      'cooldown prevents immediate re-open after manual B dismissal',
      (tester) async {
        final env = await _pumpApp(tester, appOnScreen: true);
        final shell = env.container.read(shellControllerProvider.notifier);

        env.focus.emit(focused: true);
        await tester.pumpAndSettle();
        expect(env.container.read(textEntryProvider)?.externalMode, isTrue);
        expect(env.lifecycle.openQuickMenuCalls, 1);

        // Manual B dismiss starts the 1.5s cooldown.
        shell.navigate(NavKey.b);
        await tester.pumpAndSettle();
        expect(env.container.read(textEntryProvider), isNull);
        expect(env.lifecycle.closeQuickMenuCalls, 1);

        // Immediate focus=true within 1.5s is ignored.
        env.advanceClock(const Duration(milliseconds: 500));
        env.focus.emit(focused: true);
        await tester.pumpAndSettle();
        expect(env.container.read(textEntryProvider), isNull);
        expect(env.lifecycle.openQuickMenuCalls, 1);

        // Once the 1.5s cooldown elapses, focus=true opens it again.
        env.advanceClock(const Duration(milliseconds: 1100));
        env.focus.emit(focused: true);
        await tester.pumpAndSettle();
        expect(env.container.read(textEntryProvider)?.externalMode, isTrue);
        expect(env.lifecycle.openQuickMenuCalls, 2);
      },
    );

    testWidgets('ignores focus=true while on the home screen', (tester) async {
      final env = await _pumpApp(tester, appOnScreen: false);

      env.focus.emit(focused: true);
      await tester.pumpAndSettle();

      expect(env.container.read(textEntryProvider), isNull);
      expect(env.lifecycle.openQuickMenuCalls, 0);
    });

    testWidgets('ignores focus=true when key injector is unavailable', (
      tester,
    ) async {
      final env = await _pumpApp(
        tester,
        appOnScreen: true,
        injectorAvailable: false,
      );

      env.focus.emit(focused: true);
      await tester.pumpAndSettle();

      expect(env.container.read(textEntryProvider), isNull);
      expect(env.lifecycle.openQuickMenuCalls, 0);
    });

    testWidgets('FocusOut then rapid FocusIn awaits pending closeQuickMenu', (
      tester,
    ) async {
      final env = await _pumpApp(tester, appOnScreen: true);

      env.focus.emit(focused: true);
      await tester.pumpAndSettle();
      expect(env.container.read(textEntryProvider)?.externalMode, isTrue);

      final closeBlocker = Completer<void>();
      env.lifecycle.closeBlocker = closeBlocker;
      env.lifecycle.events.clear();

      env.focus.emit(focused: false);
      await tester.pump();
      expect(env.container.read(textEntryProvider), isNull);
      expect(env.lifecycle.events, ['close:start']);

      // Rapid FocusIn before closeQuickMenu() finishes must wait.
      env.focus.emit(focused: true);
      await tester.pump();
      expect(env.lifecycle.openQuickMenuCalls, 1);
      expect(env.container.read(textEntryProvider), isNull);

      closeBlocker.complete();
      await tester.pumpAndSettle();

      expect(env.lifecycle.events, [
        'close:start',
        'close:end',
        'open:start',
        'open:end',
      ]);
      expect(env.lifecycle.openQuickMenuCalls, 2);
      expect(env.container.read(textEntryProvider)?.externalMode, isTrue);
    });

    testWidgets('FocusOut mid-open rolls back openQuickMenu without opening', (
      tester,
    ) async {
      final env = await _pumpApp(tester, appOnScreen: true);
      final openBlocker = Completer<bool>();
      env.lifecycle.openBlocker = openBlocker;

      env.focus.emit(focused: true);
      await tester.pump();
      expect(env.lifecycle.openQuickMenuCalls, 1);

      // Focus leaves before openQuickMenu completes.
      env.focus.emit(focused: false);
      await tester.pump();

      openBlocker.complete(true);
      await tester.pumpAndSettle();

      expect(env.container.read(textEntryProvider), isNull);
      expect(find.byType(VirtualKeyboard), findsNothing);
      expect(env.lifecycle.closeQuickMenuCalls, 1);
    });
  });
}
