import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';

final moonlightHelperProvider = Provider<MoonlightHelperClient>(
  (ref) => ref.read(moonlightHelperClientProvider),
);

final moonlightArtworkCacheRootProvider = Provider<String>((_) {
  final environment = Platform.environment;
  final home = environment['HOME'] ?? Directory.current.path;
  final cacheHome = environment['XDG_CACHE_HOME'];
  return cacheHome != null && cacheHome.isNotEmpty
      ? '$cacheHome/switch-launcher/moonlight/artwork'
      : '$home/.cache/switch-launcher/moonlight/artwork';
});

final moonlightApplicationsProvider =
    FutureProvider<List<MoonlightApplication>>((ref) async {
  final host = ref.watch(
      moonlightSettingsProvider.select((value) => value.value?.selectedHost));
  if (host == null) return const [];
  final apps =
      await ref.read(moonlightHelperProvider).applications(host.address);
  return Future.wait(apps.map((app) async {
    if (app.artwork == null) {
      await _cachedArtwork(ref, host.id, host.address, app.id);
    }
    return app;
  }));
});

final moonlightCatalogProvider =
    FutureProvider<List<CatalogApplication>>((ref) async {
  final config = await ref.watch(moonlightSettingsProvider.future);
  final host = config.selectedHost;
  final apps = await ref.watch(moonlightApplicationsProvider.future);
  if (host == null) return const [];
  final executable = ref.read(moonlightExecutableProvider);
  final entries = await Future.wait(apps.map((app) async {
    final command = MoonlightCommand.stream(
        host: host.address,
        application: app.title,
        profile: config.selectedProfile);
    final artwork = app.artwork?.toFilePath() ??
        await _cachedArtwork(ref, host.id, host.address, app.id);
    return CatalogApplicationAdapter(
      namespace: 'moonlight',
      sourceId: '${host.id}:${app.id}',
      source: CatalogSource(
        kind: CatalogSourceKind.moonlight,
        groupId: host.id,
      ),
      title: app.title,
      subtitle: host.name,
      badge: 'STREAM',
      artwork: artwork == null ? null : Uri.file(artwork),
      launchSpec: ApplicationLaunchSpec(
        executable: executable,
        arguments: command.processArguments,
        profile: AppProfile.realtime,
        guideAction: GuideAction.close,
      ),
    );
  }));
  return entries;
});

Future<String?> _cachedArtwork(
    Ref ref, String hostId, String address, int appId) async {
  final root = ref.read(moonlightArtworkCacheRootProvider);
  final path = '$root/$hostId/$appId.img';
  final file = File(path);
  if (await _isValidImage(file)) return path;
  if (await file.exists()) await file.delete();
  try {
    final uri =
        await ref.read(moonlightHelperProvider).artwork(address, appId, path);
    return uri != null && await _isValidImage(File(uri.toFilePath()))
        ? uri.toFilePath()
        : null;
  } on MoonlightHelperException {
    // Missing artwork is local to one tile and must not fail the catalogue.
    return null;
  }
}

Future<bool> _isValidImage(File file) async {
  if (!await file.exists() || await file.length() > 16 * 1024 * 1024) {
    return false;
  }
  final bytes = await file
      .openRead(0, 8)
      .fold<List<int>>(<int>[], (buffer, chunk) => buffer..addAll(chunk));
  const png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  final isPng = bytes.length >= 8 &&
      List.generate(8, (index) => bytes[index] == png[index]).every((v) => v);
  final isJpeg = bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;
  return isPng || isJpeg;
}
