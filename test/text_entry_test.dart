// The virtual keyboard in the application: it owns every key while open,
// takes a physical keyboard as typed text, and never stays stuck.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/shell/input/text_entry_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

import 'support/lifecycle_fakes.dart';

class _App {
  _App(this.tester, this.container, this.input);

  final WidgetTester tester;
  final ProviderContainer container;
  final ManualInputService input;

  ShellController get shell => container.read(shellControllerProvider.notifier);
  ShellMode get mode => container.read(shellControllerProvider);
  TextEntryState? get entry => container.read(textEntryProvider);
  String? get text => entry?.keyboard.text;

  /// Opens the keyboard; the returned reader gives the answer once closed.
  Future<({bool done, String? value}) Function()> open({
    String initialText = '',
    int? maxLength,
    bool allowEmpty = false,
  }) async {
    var done = false;
    String? value;
    unawaited(
      container
          .read(textEntryProvider.notifier)
          .open(
            TextEntryRequest(
              title: 'Name',
              initialText: initialText,
              maxLength: maxLength,
              allowEmpty: allowEmpty,
            ),
          )
          .then((answer) {
            done = true;
            value = answer;
          }),
    );
    await tester.pumpAndSettle();
    return () => (done: done, value: value);
  }

  Future<void> pad(List<NavKey> keys) async {
    for (final key in keys) {
      shell.navigate(key);
    }
    await tester.pumpAndSettle();
  }

  Future<void> type(LogicalKeyboardKey key, [String? character]) async {
    await tester.sendKeyDownEvent(key, character: character);
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }
}

Future<_App> _app(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final input = ManualInputService();
  await input.start([]);
  final container = ProviderContainer(
    overrides: [
      bootstrapProvider.overrideWith((ref) async {}),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      compositorWarningProvider.overrideWithValue(null),
      settingsProvider.overrideWithValue(
        const Settings(
          statusBar: StatusBarSettings(showClock: false),
          language: 'fr',
        ),
      ),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue(const []),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await input.dispose();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const LauncherApp()),
  );
  await tester.pumpAndSettle();
  return _App(tester, container, input);
}

Finder get _keyboard => find.byType(VirtualKeyboard);

void main() {
  testWidgets('A types, Y is a space, X deletes, + validates', (tester) async {
    final app = await _app(tester);
    final answer = await app.open();
    expect(_keyboard, findsOneWidget);
    // French interface: AZERTY, cursor on « a ».
    await app.pad([NavKey.a, NavKey.right, NavKey.a, NavKey.y, NavKey.a]);
    expect(app.text, 'az z');
    await app.pad([NavKey.x]);
    expect(app.text, 'az ');
    await app.pad([NavKey.l, NavKey.l, NavKey.x]);
    expect(app.text, 'z ', reason: 'L moves the caret, X deletes before it');
    await app.pad([NavKey.r, NavKey.plus]);
    expect(_keyboard, findsNothing);
    expect(answer(), (done: true, value: 'z '));
  });

  testWidgets('B closes without an answer', (tester) async {
    final app = await _app(tester);
    final answer = await app.open(initialText: 'Prey');
    await app.pad([NavKey.a, NavKey.b]);
    expect(app.entry, isNull);
    expect(answer(), (done: true, value: null));
  });

  testWidgets('an empty value is refused unless allowed', (tester) async {
    final app = await _app(tester);
    var answer = await app.open(initialText: '  ');
    await app.pad([NavKey.plus]);
    expect(app.entry, isNotNull);
    expect(answer().done, isFalse);

    // Asking again cancels the previous request.
    final first = answer;
    answer = await app.open(allowEmpty: true);
    expect(first(), (done: true, value: null));
    await app.pad([NavKey.plus]);
    expect(answer(), (done: true, value: ''));
  });

  testWidgets('a physical keyboard types into the text', (tester) async {
    final app = await _app(tester);
    final answer = await app.open(initialText: 'fl');
    await app.type(LogicalKeyboardKey.keyX, 'x');
    await app.type(LogicalKeyboardKey.keyY, 'y');
    await app.type(LogicalKeyboardKey.space, ' ');
    await app.type(LogicalKeyboardKey.minus, '-');
    await app.type(LogicalKeyboardKey.keyE, 'é');
    expect(app.text, 'flxy -é');
    await app.type(LogicalKeyboardKey.backspace);
    await app.type(LogicalKeyboardKey.home);
    await app.type(LogicalKeyboardKey.delete);
    await app.type(LogicalKeyboardKey.arrowRight);
    await app.type(LogicalKeyboardKey.keyA, 'a');
    expect(app.text, 'laxy -');
    await app.type(LogicalKeyboardKey.enter);
    expect(answer(), (done: true, value: 'laxy -'));

    final other = await app.open(initialText: 'x');
    await app.type(LogicalKeyboardKey.escape);
    expect(other(), (done: true, value: null));
    expect(app.mode, ShellMode.home);
  });

  testWidgets('closed, the keys keep their usual meaning', (tester) async {
    final app = await _app(tester);
    app.shell.openSettings();
    await tester.pumpAndSettle();
    final answer = await app.open();
    // Escape closes the keyboard only; the next one acts on the page.
    await app.type(LogicalKeyboardKey.escape);
    expect(answer().done, isTrue);
    expect(app.mode, ShellMode.settings);
    await app.type(LogicalKeyboardKey.arrowDown);
    expect(app.container.read(settingsNavProvider).categoryIndex, 1);
    await app.type(LogicalKeyboardKey.escape);
    expect(app.mode, ShellMode.home);
  });

  testWidgets('it owns every key above Settings', (tester) async {
    final app = await _app(tester);
    app.shell.openSettings();
    await tester.pumpAndSettle();
    await app.open();
    await app.pad([NavKey.down, NavKey.r, NavKey.quickMenu]);
    expect(app.container.read(settingsNavProvider).categoryIndex, 0);
    expect(app.mode, ShellMode.settings);
    expect(app.entry, isNotNull);
  });

  testWidgets('leaving Settings closes it', (tester) async {
    final app = await _app(tester);
    app.shell.openSettings();
    await tester.pumpAndSettle();
    final answer = await app.open();
    app.shell.leaveSettings();
    await tester.pumpAndSettle();
    expect(app.entry, isNull);
    expect(answer(), (done: true, value: null));
    expect(_keyboard, findsNothing);
  });

  testWidgets('a held X keeps deleting, until released', (tester) async {
    final app = await _app(tester);
    await app.open(initialText: 'abcdefgh');
    app.input.sendKey(NavKey.x);
    await tester.pump(const Duration(milliseconds: 700));
    app.input.sendKey(NavKey.x, pressed: false);
    await tester.pumpAndSettle();
    final left = app.text!;
    expect(left.length, lessThan(6));
    await tester.pump(const Duration(milliseconds: 500));
    expect(app.text, left);
  });

  testWidgets('a tap types a key, the page behind stays put', (tester) async {
    final app = await _app(tester);
    final answer = await app.open();
    await tester.tap(find.bySemanticsLabel('e'));
    await tester.pumpAndSettle();
    expect(app.text, 'e');
    app.shell.touch(const TouchItem(TouchArea.dock, 0));
    expect(app.text, 'e');
    await tester.tap(find.bySemanticsLabel('OK'));
    await tester.pumpAndSettle();
    expect(answer(), (done: true, value: 'e'));
  });

  testWidgets('a long value scrolls to keep the caret in view', (tester) async {
    final app = await _app(tester);
    await app.open(initialText: 'flatpak run --branch=stable ' * 6);
    final caret = find.byKey(const ValueKey('virtual-keyboard-caret'));
    expect(tester.getRect(caret).right, lessThan(1920));
    await app.type(LogicalKeyboardKey.home);
    expect(tester.getRect(caret).left, greaterThan(0));
    expect(tester.getRect(caret).left, lessThan(400));
  });

  test('opening the Guide closes it', () async {
    final input = ManualInputService();
    await input.start([]);
    final lifecycle = _GuideController();
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(lifecycle),
        lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        compositorWarningProvider.overrideWithValue(null),
        settingsProvider.overrideWithValue(
          const Settings(statusBar: StatusBarSettings(showClock: false)),
        ),
        sectionsProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(lifecycle.dispose);
    addTearDown(input.dispose);
    container.read(shellControllerProvider.notifier);
    final answer = container
        .read(textEntryProvider.notifier)
        .open(const TextEntryRequest(title: 'Name', initialText: 'abc'));

    lifecycle.signals.add(ControllerSignal.guideMenu);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(textEntryProvider), isNull);
    expect(await answer, isNull);
    expect(container.read(overlayProvider), isNotNull);
  });

  test('the same press from the pad and a keyboard counts once', () async {
    var now = Duration.zero;
    final input = ManualInputService();
    await input.start([]);
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        settingsProvider.overrideWithValue(
          const Settings(statusBar: StatusBarSettings(showClock: false)),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(input.dispose);
    final handler = Provider(
      (ref) => TextEntryInput(ref, monotonic: () => now),
    );
    final keys = container.read(handler);
    unawaited(
      container
          .read(textEntryProvider.notifier)
          .open(const TextEntryRequest(title: 'Name', initialText: 'abc')),
    );
    String text() => container.read(textEntryProvider)!.keyboard.text;

    TestWidgetsFlutterBinding.ensureInitialized();
    const backspace = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.backspace,
      logicalKey: LogicalKeyboardKey.backspace,
      timeStamp: Duration.zero,
    );
    keys.handle(NavKey.b);
    expect(container.read(textEntryProvider), isNull);
    unawaited(
      container
          .read(textEntryProvider.notifier)
          .open(const TextEntryRequest(title: 'Name', initialText: 'abc')),
    );
    now += const Duration(milliseconds: 10);
    keys.handleKey(backspace);
    expect(text(), 'abc', reason: 'the echo of the pad’s B');
    now += const Duration(milliseconds: 100);
    keys.handleKey(backspace);
    expect(text(), 'ab');
  });
}

/// A lifecycle whose only job is to announce that the Guide opened.
class _GuideController extends AppController {
  _GuideController()
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      ) {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => signals.close();

  final signals = StreamController<ControllerSignal>.broadcast();

  @override
  Stream<ControllerSignal> get onSignal => signals.stream;
}
