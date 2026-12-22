// Frees decoded artwork memory while an application hides the launcher.

import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Cap kept while an application owns the screen: enough for small notice or
/// toast images without keeping the decoded home row in RAM.
const int hiddenImageCacheMaxBytes = 8 * 1024 * 1024;

/// Read once at startup; lives as long as the application.
final imageCacheTrimmerProvider = Provider<void>((ref) {
  final cache = PaintingBinding.instance.imageCache;
  final normalMaxBytes = cache.maximumSizeBytes;
  final hiddenMaxBytes = math.min(normalMaxBytes, hiddenImageCacheMaxBytes);

  void apply({required bool hidden}) {
    if (hidden) {
      final before = cache.currentSizeBytes;
      cache
        ..clear()
        ..clearLiveImages()
        ..maximumSizeBytes = hiddenMaxBytes;
      Log.app.fine(
        'image cache trimmed while hidden ($before B cleared, '
        'cap $hiddenMaxBytes B)',
      );
    } else {
      cache.maximumSizeBytes = normalMaxBytes;
    }
  }

  ref.listen(
    launcherUiHiddenProvider,
    (_, hidden) => apply(hidden: hidden),
    fireImmediately: true,
  );
  ref.onDispose(() => cache.maximumSizeBytes = normalMaxBytes);
});
