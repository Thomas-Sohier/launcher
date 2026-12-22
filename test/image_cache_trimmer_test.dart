import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/image_cache_trimmer.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;

  void set({required bool value}) => state = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('clears and caps image cache while hidden, then restores cap', () {
    final cache = PaintingBinding.instance.imageCache;
    final originalMax = cache.maximumSizeBytes;
    addTearDown(() => cache.maximumSizeBytes = originalMax);
    cache.maximumSizeBytes = 100 * 1024 * 1024;

    final hidden = NotifierProvider<_Flag, bool>(_Flag.new);
    final container = ProviderContainer(
      overrides: [
        launcherUiHiddenProvider.overrideWith((ref) => ref.watch(hidden)),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(imageCacheTrimmerProvider, (_, _) {});
    addTearDown(sub.close);
    expect(cache.maximumSizeBytes, 100 * 1024 * 1024);

    container.read(hidden.notifier).set(value: true);
    container.read(launcherUiHiddenProvider);
    expect(cache.maximumSizeBytes, hiddenImageCacheMaxBytes);
    expect(cache.currentSize, 0);
    expect(cache.liveImageCount, 0);

    container.read(hidden.notifier).set(value: false);
    container.read(launcherUiHiddenProvider);
    expect(cache.maximumSizeBytes, 100 * 1024 * 1024);

    container.read(hidden.notifier).set(value: true);
    container.read(launcherUiHiddenProvider);
    expect(cache.maximumSizeBytes, hiddenImageCacheMaxBytes);
    container.dispose();
    expect(cache.maximumSizeBytes, 100 * 1024 * 1024);
  });

  test(
    'does not raise a pre-existing cap smaller than hiddenImageCacheMaxBytes',
    () {
      final cache = PaintingBinding.instance.imageCache;
      final originalMax = cache.maximumSizeBytes;
      addTearDown(() => cache.maximumSizeBytes = originalMax);
      const smallCap = 2 * 1024 * 1024;
      cache.maximumSizeBytes = smallCap;

      final hidden = NotifierProvider<_Flag, bool>(_Flag.new);
      final container = ProviderContainer(
        overrides: [
          launcherUiHiddenProvider.overrideWith((ref) => ref.watch(hidden)),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(imageCacheTrimmerProvider, (_, _) {});
      addTearDown(sub.close);
      container.read(hidden.notifier).set(value: true);
      container.read(launcherUiHiddenProvider);
      expect(cache.maximumSizeBytes, smallCap);

      container.read(hidden.notifier).set(value: false);
      container.read(launcherUiHiddenProvider);
      expect(cache.maximumSizeBytes, smallCap);
    },
  );
}
