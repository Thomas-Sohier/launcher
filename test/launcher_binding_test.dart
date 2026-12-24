// The main window is left out of the frames while it is covered, and comes
// back up to date.

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/app/launcher_binding.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding
    with CoveredMainView {}

/// Counts the pictures sent to the engine.
class _CountingView extends TestFlutterView {
  _CountingView(TestFlutterView view, {this.id, Size? size})
    : _size = size,
      super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  final int? id;
  Size? _size;
  int sent = 0;

  @override
  int get viewId => id ?? super.viewId;

  @override
  Size get physicalSize => _size ?? super.physicalSize;

  set customSize(Size value) => _size = value;

  @override
  void render(ui.Scene scene, {Size? size}) => sent++;
}

class _Views extends LauncherViewsNotifier {
  @override
  GuideViewStatus build() => const GuideViewAbsent();

  void set(GuideViewStatus next) => state = next;
}

void main() {
  final binding = _Binding();

  testWidgets('a covered main view is no longer drawn, the other one is', (
    tester,
  ) async {
    final main = _CountingView(tester.view);
    final guide = _CountingView(tester.view, id: 42);
    addTearDown(() {
      binding
        ..mainViewCovered = false
        ..setGuideView(viewId: null, visible: false);
    });
    Future<void> show(String text) => tester.pumpWidget(
      wrapWithView: false,
      ViewCollection(
        views: [
          for (final view in [main, guide])
            View(
              view: view,
              child: Text(text, textDirection: TextDirection.ltr),
            ),
        ],
      ),
    );
    (int, int) sent() {
      final counts = (main.sent, guide.sent);
      main.sent = guide.sent = 0;
      return counts;
    }

    await show('a');
    sent();
    await show('b');
    expect(sent(), (1, 1));

    binding.mainViewCovered = true;
    await show('c');
    expect(sent(), (1, 1), reason: 'one last picture');
    await show('d');
    await show('e');
    expect(sent(), (0, 2));

    tester.view.physicalSize = const Size(1000, 500);
    addTearDown(tester.view.resetPhysicalSize);
    await show('f');
    expect(main.sent, 1, reason: 'the window waits for its new size');
    sent();
    await show('g');
    expect(sent(), (0, 1));

    binding.mainViewCovered = false;
    expect(binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(sent(), (1, 1));
  });

  testWidgets('a hidden Guide view is no longer drawn, the main one is', (
    tester,
  ) async {
    final main = _CountingView(tester.view);
    final guide = _CountingView(
      tester.view,
      id: 42,
      size: const Size(800, 600),
    );
    addTearDown(() {
      binding
        ..mainViewCovered = false
        ..setGuideView(viewId: null, visible: false);
    });
    Future<void> show(String text) => tester.pumpWidget(
      wrapWithView: false,
      ViewCollection(
        views: [
          for (final view in [main, guide])
            View(
              view: view,
              child: Text(text, textDirection: TextDirection.ltr),
            ),
        ],
      ),
    );
    (int, int) sent() {
      final counts = (main.sent, guide.sent);
      main.sent = guide.sent = 0;
      return counts;
    }

    binding.setGuideView(viewId: 42, visible: false);
    await show('a');
    await show('b');
    expect(sent(), (2, 0));

    guide.customSize = const Size(1000, 500);
    await show('c');
    expect(sent(), (1, 0));

    binding.setGuideView(viewId: 42, visible: true);
    expect(binding.hasScheduledFrame, isTrue);
    await show('d');
    expect(sent(), (1, 1));

    binding.setGuideView(viewId: 42, visible: false);
    await show('e');
    expect(sent(), (1, 0));
  });

  test('covered: an application on screen and the Guide window above', () {
    final onScreen = NotifierProvider<_Flag, bool>(_Flag.new);
    final container = ProviderContainer(
      overrides: [
        applicationInFrontProvider.overrideWith((ref) => ref.watch(onScreen)),
        launcherViewsProvider.overrideWith(_Views.new),
      ],
    );
    addTearDown(container.dispose);
    container.read(coveredMainViewProvider);
    final views = container.read(launcherViewsProvider.notifier) as _Views;
    bool covered() {
      container.read(mainViewCoveredProvider);
      return binding.mainViewCovered;
    }

    expect(covered(), isFalse);
    expect(binding.guideViewId, isNull);
    expect(binding.guideViewVisible, isFalse);
    container.read(onScreen.notifier).toggle();
    expect(covered(), isFalse, reason: 'no window of its own');
    views.set(const GuideViewMenu(42));
    expect(covered(), isTrue);
    expect(binding.guideViewId, 42);
    expect(binding.guideViewVisible, isTrue);
    // Back at the home: the launcher shows behind the menu.
    container.read(onScreen.notifier).toggle();
    expect(covered(), isFalse);
    container.read(onScreen.notifier).toggle();
    expect(covered(), isTrue);
    views.set(const GuideViewHidden(42));
    expect(covered(), isFalse);
    expect(binding.guideViewId, 42);
    expect(binding.guideViewVisible, isFalse);
  });
}

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}
