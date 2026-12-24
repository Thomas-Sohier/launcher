import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';

class _FakeGuideWindow implements GuideWindowPlatform {
  int createCalls = 0;
  int showCalls = 0;
  int hideCalls = 0;
  Object? createError;
  Object? showError;
  Object? hideError;

  @override
  Future<int> create() async {
    createCalls++;
    if (createError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    return 42;
  }

  @override
  Future<void> show() async {
    showCalls++;
    if (showError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }

  int noticeCalls = 0;

  @override
  Future<void> showNotice() async => noticeCalls++;

  @override
  Future<void> hide() async {
    hideCalls++;
    if (hideError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'shares one native view across repeated open/close operations',
    () async {
      final platform = _FakeGuideWindow();
      final container = ProviderContainer(
        overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
      );
      addTearDown(container.dispose);
      final views = container.read(launcherViewsProvider.notifier);

      await views.showGuide();
      await views.hideGuide();
      await views.showGuide();

      expect(platform.createCalls, 1);
      expect(platform.showCalls, 2);
      expect(platform.hideCalls, 1);
      expect(container.read(launcherViewsProvider).viewId, 42);
      expect(container.read(launcherViewsProvider), isA<GuideViewMenu>());
    },
  );

  test(
    'keeps mono-view fallback when native creation is unavailable',
    () async {
      final platform = _FakeGuideWindow()
        ..createError = UnsupportedError('no layer shell');
      final container = ProviderContainer(
        overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
      );
      addTearDown(container.dispose);

      await container.read(launcherViewsProvider.notifier).showGuide();

      final state = container.read(launcherViewsProvider);
      expect(state, isA<GuideViewAbsent>());
      expect((state as GuideViewAbsent).failure, isA<UnsupportedError>());
      expect(platform.showCalls, 0);
    },
  );

  test('a failed show leaves the menu to the main view', () async {
    final platform = _FakeGuideWindow()..showError = StateError('show');
    final container = ProviderContainer(
      overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
    );
    addTearDown(container.dispose);
    final views = container.read(launcherViewsProvider.notifier);

    await views.show();
    expect(views.visible, isFalse);

    // The view is kept for the next attempt.
    platform.showError = null;
    await views.show();
    expect(views.visible, isTrue);
    expect(platform.createCalls, 1);
  });

  test('a failed hide never claims the window is hidden', () async {
    final platform = _FakeGuideWindow();
    final container = ProviderContainer(
      overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
    );
    addTearDown(container.dispose);
    final views = container.read(launcherViewsProvider.notifier);
    await views.show();

    platform.hideError = StateError('hide');
    await views.hide();
    expect(views.visible, isTrue);

    platform.hideError = null;
    await views.hide();
    expect(views.visible, isFalse);
  });

  test('a notice is hidden again, unless a menu took the window', () async {
    final platform = _FakeGuideWindow();
    final container = ProviderContainer(
      overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
    );
    addTearDown(container.dispose);
    final views = container.read(launcherViewsProvider.notifier);

    await views.showNotice();
    expect(container.read(launcherViewsProvider), isNot(isA<GuideViewMenu>()));
    await views.hideNotice();
    expect(platform.hideCalls, 1);

    // Asked for while the notice is still being shown: the menu still wins.
    final notice = views.showNotice();
    final menu = views.show();
    await Future.wait([notice, menu]);
    await views.showNotice();
    await views.hideNotice();
    expect(platform.noticeCalls, 2);
    expect(platform.showCalls, 1);
    expect(platform.hideCalls, 1);
    expect(container.read(launcherViewsProvider), isA<GuideViewMenu>());
  });

  test(
    'drawsAboveApplication is true whenever a native overlay view exists',
    () async {
      final platform = _FakeGuideWindow();
      final container = ProviderContainer(
        overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
      );
      addTearDown(container.dispose);
      final views = container.read(launcherViewsProvider.notifier);

      expect(await views.drawsAboveApplication(), isTrue);
      expect(platform.createCalls, 1);
    },
  );

  test(
    'drawsAboveApplication is false when native view creation fails',
    () async {
      final platform = _FakeGuideWindow()
        ..createError = UnsupportedError('no overlay');
      final container = ProviderContainer(
        overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
      );
      addTearDown(container.dispose);
      final views = container.read(launcherViewsProvider.notifier);

      expect(await views.drawsAboveApplication(), isFalse);
    },
  );

  test('view states are equal by value', () {
    const state = GuideViewMenu(1);
    final same = GuideViewMenu(state.viewId);
    expect(same, state);
    expect(same.hashCode, state.hashCode);
    for (final other in <GuideViewStatus>[
      const GuideViewMenu(2),
      const GuideViewHidden(1),
      const GuideViewNotice(1),
      const GuideViewAbsent(),
    ]) {
      expect(other, isNot(state));
    }
    expect(
      const GuideViewAbsent(failure: 'failed'),
      isNot(const GuideViewAbsent()),
    );
  });

  test('serial queue continues after an unexpected error', () async {
    final platform = _FakeGuideWindow();
    var attempts = 0;
    final container = ProviderContainer(
      overrides: [
        guideWindowPlatformProvider.overrideWith((_) {
          attempts++;
          if (attempts == 1) throw StateError('unexpected provider error');
          return platform;
        }),
      ],
    );
    addTearDown(container.dispose);
    final views = container.read(launcherViewsProvider.notifier);

    final first = views.showGuide();
    container.invalidate(guideWindowPlatformProvider);
    final second = views.showGuide();
    await expectLater(
      first,
      throwsA(
        predicate<Object>((e) => '$e'.contains('unexpected provider error')),
      ),
    );
    await second;

    expect(platform.createCalls, 1);
    expect(platform.showCalls, 1);
    expect(container.read(launcherViewsProvider), isA<GuideViewMenu>());
  });

  testWidgets(
    'LauncherViewsRoot does not drive the Guide window on overlay changes',
    (tester) async {
      final platform = _FakeGuideWindow();
      final container = ProviderContainer(
        overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        wrapWithView: false,
        UncontrolledProviderScope(
          container: container,
          child: const LauncherViewsRoot(child: SizedBox.shrink()),
        ),
      );
      container.read(overlayProvider.notifier).show();
      await tester.pump();
      container.read(overlayProvider.notifier).move(1);
      await tester.pump();
      container.read(overlayProvider.notifier).hide();
      await tester.pump();

      expect(platform.createCalls, 0);
      expect(platform.showCalls, 0);
      expect(platform.hideCalls, 0);
      // Same root with and without the Guide view: another one would move the
      // whole home, and rebuild it as the menu opens.
      expect(find.byType(ViewCollection), findsOneWidget);
    },
  );
}
