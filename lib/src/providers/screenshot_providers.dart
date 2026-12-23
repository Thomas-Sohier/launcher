// Screenshot capture, Riverpod-wrapped.
//
// The only place that selects a platform backend for [ScreenshotPort].

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/screenshot/application/linux_screenshot.dart';
import 'package:switch_launcher/src/features/screenshot/application/screenshot_port.dart';

ScreenshotPort platformScreenshot() {
  if (Platform.isLinux) return LinuxScreenshot();
  return const UnsupportedScreenshot();
}

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
ScreenshotPort Function() createScreenshotPort = platformScreenshot;

final screenshotPortProvider = Provider<ScreenshotPort>(
  (_) => createScreenshotPort(),
);
