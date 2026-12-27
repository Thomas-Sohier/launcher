import 'dart:io';

import 'package:flutter/services.dart';
import 'package:launcher_ui/launcher_ui.dart';

/// The bundled fonts, every weight, as the kiosk renders them: the test font
/// is much wider, and overflows where they do not.
Future<void> loadBundledFonts() async {
  for (final (family, prefix) in const [
    (LauncherTheme.fontFamily, 'PlusJakartaSans-'),
    (LauncherTheme.monoFamily, 'JetBrainsMono-'),
    ('Lucide', 'Lucide'),
  ]) {
    final loader = FontLoader(family);
    for (final file in Directory('assets/fonts').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!name.startsWith(prefix) || !name.endsWith('.ttf')) continue;
      loader.addFont(Future.value(file.readAsBytesSync().buffer.asByteData()));
    }
    await loader.load();
  }
}
