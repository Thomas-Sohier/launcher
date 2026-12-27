// Steam Big Picture (see features/big_picture). The only place that knows which
// backends exist.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/big_picture/application/big_picture_port.dart';
import 'package:switch_launcher/src/features/big_picture/application/linux_big_picture.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

BigPicturePort platformBigPicture() {
  if (Platform.isLinux) {
    return LinuxBigPicture(SourceEnvironment.fromMap(Platform.environment));
  }
  return const UnsupportedBigPicture();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it so
/// no test looks for the developer's Steam.
BigPicturePort Function() createBigPicturePort = platformBigPicture;

final bigPicturePortProvider = Provider<BigPicturePort>(
  (_) => createBigPicturePort(),
);

/// What the dock's Steam button opens; null hides it. Looked up again with the
/// Steam games, and off with them (`source_steam`).
final bigPictureProvider = FutureProvider<CatalogApplication?>((ref) async {
  if (!ref.watch(settingsProvider.select((s) => s.sources.steam))) return null;
  ref.watch(appSourceTilesProvider(CatalogSourceKind.steam));
  return ref.watch(bigPicturePortProvider).application();
});
