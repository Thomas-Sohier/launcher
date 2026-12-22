import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';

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

  @override
  Future<void> show() async => showCalls++;

  int noticeCalls = 0;

  @override
  Future<void> showNotice() async => noticeCalls++;

  @override
  Future<void> hide() async => hideCalls++;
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
}
