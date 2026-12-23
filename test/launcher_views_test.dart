import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

class _FakeGuideWindow implements GuideWindowPlatform {
  int createCalls = 0;
  int showCalls = 0;
  int hideCalls = 0;
  Object? createError;

  @override
  Future<int> create() async {
    createCalls++;
    if (createError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    return 42;
  }

  bool aboveOnly = false;

  @override
  Future<bool> aboveApplicationsOnly() async => aboveOnly;

  @override
  Future<void> show() async => showCalls++;

  int noticeCalls = 0;

  @override
  Future<void> showNotice() async => noticeCalls++;

  @override
  Future<void> hide() async => hideCalls++;
}

class _Controller extends Fake implements AppController {
  bool inFront = false;

  @override
  LifecycleSnapshot get snapshot => LifecycleSnapshot(
    state: LifecycleState.paused,
    applicationId: 'a',
    title: 'A',
    applicationInFront: inFront,
  );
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
      expect(container.read(launcherViewsProvider).guideViewId, 42);
      expect(container.read(launcherViewsProvider).nativeGuideVisible, isTrue);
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
      expect(state.guideViewId, isNull);
      expect(state.nativeGuideVisible, isFalse);
      expect(state.error, isA<UnsupportedError>());
      expect(platform.showCalls, 0);
    },
  );

  test('a notice is hidden again, unless a menu took the window', () async {
    final platform = _FakeGuideWindow();
    final container = ProviderContainer(
      overrides: [guideWindowPlatformProvider.overrideWithValue(platform)],
    );
    addTearDown(container.dispose);
    final views = container.read(launcherViewsProvider.notifier);

    await views.showNotice();
    expect(container.read(launcherViewsProvider).nativeGuideVisible, isFalse);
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
    expect(container.read(launcherViewsProvider).nativeGuideVisible, isTrue);
  });

  test(
    'drawsAboveApplication is true whenever a native overlay view exists',
    () async {
      // STEAM_OVERLAY (Gamescope) and wlr-layer-shell (Sway) report
      // aboveApplicationsOnly = false because they can also draw above the
      // launcher, yet they still composite above the running application.
      final platform = _FakeGuideWindow()..aboveOnly = false;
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

  test(
    'a window drawn above applications only leaves the launcher alone',
    () async {
      final platform = _FakeGuideWindow()..aboveOnly = true;
      final controller = _Controller();
      final container = ProviderContainer(
        overrides: [
          guideWindowPlatformProvider.overrideWithValue(platform),
          appControllerProvider.overrideWithValue(controller),
        ],
      );
      addTearDown(container.dispose);
      final views = container.read(launcherViewsProvider.notifier);
      bool visible() =>
          container.read(launcherViewsProvider).nativeGuideVisible;

      expect(await views.drawsAboveApplication(), isTrue);
      // Guide menu opened from the home: the launcher has the screen.
      await views.show();
      expect(platform.showCalls, 0);
      expect(visible(), isFalse);

      // Above the application, then the launcher comes back to the front.
      controller.inFront = true;
      await views.show();
      expect(platform.showCalls, 1);
      expect(visible(), isTrue);
      controller.inFront = false;
      await views.show();
      expect(platform.hideCalls, 1);
      expect(visible(), isFalse);
    },
  );

  test('view states are equal by value', () {
    const state = LauncherViewsState(guideViewId: 1, guideVisible: true);
    final same = const LauncherViewsState().copyWith(
      guideViewId: 1,
      guideVisible: true,
    );
    expect(same, state);
    expect(same.hashCode, state.hashCode);
    for (final other in [
      state.copyWith(guideViewId: 2),
      state.copyWith(guideVisible: false),
      state.copyWith(notice: true),
      state.copyWith(error: 'failed'),
    ]) {
      expect(other, isNot(state));
    }
  });

  test('view state preserves invariants and explicit error clearing', () {
    const absent = LauncherViewsState();
    expect(absent.status, isA<GuideViewAbsent>());
    expect(absent.copyWith(guideVisible: true), absent);

    const notice = LauncherViewsState(
      guideViewId: 7,
      guideVisible: true,
      notice: true,
    );
    expect(notice.status, isA<GuideViewNotice>());
    final hidden = notice.copyWith(guideVisible: false);
    expect(hidden.status, isA<GuideViewHidden>());
    expect(hidden.notice, isFalse);

    final withError = hidden.copyWith(error: 'boom');
    expect(withError.copyWith(guideVisible: true).error, 'boom');
    expect(withError.copyWith(clearError: true).error, isNull);
    expect(withError.copyWith(guideVisible: true).status, isA<GuideViewMenu>());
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
    expect(container.read(launcherViewsProvider).nativeGuideVisible, isTrue);
    expect(container.read(launcherViewsProvider).error, isNull);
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
    },
  );
}
