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
    if (createError case final error?) throw error;
    return 42;
  }

  @override
  Future<void> show() async => showCalls++;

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
}
