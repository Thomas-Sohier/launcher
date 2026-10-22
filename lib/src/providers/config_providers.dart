// Config service layer, Riverpod-wrapped (§10).
//
// [configLoaderProvider] injects the plain [ConfigLoader] I/O service configured
// for ~/.config/{appName}/config.toml. [ConfigNotifier] owns the parsed config
// as async state: it seeds a default file on first run, loads it, and persists
// mutations atomically in place without tearing down the UI tree.

import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';

import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

// Public compatibility export; catalog aggregation is implemented in the
// catalog layer, not in this configuration service.
export 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart'
    show sectionsProvider, catalogSectionsProvider, moonlightCatalogProvider;

/// Configuration par défaut injectée à la première exécution si aucun fichier n'existe.
const String kDefaultConfig = '''
[settings]
user_name = "Kiosk"
accent = "#00E5FF"
guide_binding = "GAMEPAD_BTN_MODE"
launcher_app_id = "fl_launcher"

[[menu]]
name = "Apps"
''';

/// Nom du sous-dossier dans ~/.config/ (peut être overridé dans ProviderScope pour les tests).
final configAppNameProvider = Provider<String>((ref) => 'switch-launcher');

/// Service d'E/S fichier ciblant ~/.config/{appName}/config.toml.
final configLoaderProvider = Provider<ConfigLoader>((ref) {
  final appName = ref.watch(configAppNameProvider);
  return ConfigLoader(appName: appName);
});

/// Source de vérité asynchrone pour la configuration complète.
final configProvider = AsyncNotifierProvider<ConfigNotifier, LauncherConfig>(
  ConfigNotifier.new,
);

class ConfigNotifier extends AsyncNotifier<LauncherConfig> {
  ConfigLoader get _loader => ref.read(configLoaderProvider);
  Future<void> _mutationTail = Future<void>.value();

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _mutationTail.then<void>((_) => action());
    _mutationTail = next.then<void>((_) {}, onError: (_, __) {});
    return next;
  }

  @override
  Future<LauncherConfig> build() async {
    // 1. Initialise le fichier par défaut si inexistant dans ~/.config/{appName}/
    await _loader.seedIfMissing(kDefaultConfig);

    // 2. Charge et parse le fichier TOML
    return _loader.load();
  }

  /// Recharge manuellement la configuration depuis le disque (ex: après modif externe).
  Future<void> reload() => _enqueue(() async {
    final loaded = await _loader.load();
    state = AsyncData(loaded);
  });

  /// Persiste le nouveau mapping Guide de façon ciblée (préserve les commentaires TOML).
  Future<void> saveGuideBinding(Binding learned) {
    final encoded = learned.encode();
    return _enqueue(() async {
      await _loader.saveGuideBinding(encoded);
      final current = state.value;
      if (current != null) state = AsyncData(current.withGuideBinding(encoded));
    });
  }

  /// Sauvegarde complète de la configuration (settings + menus) avec écriture atomique.
  Future<void> saveConfig(LauncherConfig newConfig) {
    return _enqueue(() async {
      try {
        await _loader.save(newConfig);
        state = AsyncData(newConfig);
      } catch (e, st) {
        developer.log(
          'Failed to save config to ${_loader.configPath}',
          name: 'ConfigNotifier',
          error: e,
          stackTrace: st,
        );
        rethrow;
      }
    });
  }

  /// Met à jour uniquement les paramètres globaux (Settings) et persiste sur le disque.
  Future<void> saveSettings(Settings newSettings) {
    final base = state.value?.settings;
    if (base == null) return Future<void>.value();
    return _enqueue(() async {
      final current = state.value;
      if (current == null) return;
      final settings = _mergeSettings(base, current.settings, newSettings);
      await _loader.save(
        LauncherConfig(settings: settings, sections: current.sections),
      );
      state = AsyncData(
        LauncherConfig(settings: settings, sections: current.sections),
      );
    });
  }
}

Settings _mergeSettings(Settings base, Settings current, Settings next) {
  bool listChanged(List<String> a, List<String> b) => !listEquals(a, b);
  bool setChanged(Set<String> a, Set<String> b) => !setEquals(a, b);
  return current.copyWith(
    background: next.background != base.background
        ? next.background
        : current.background,
    guideBinding: next.guideBinding != base.guideBinding
        ? next.guideBinding
        : current.guideBinding,
    fallbackBindings: listChanged(next.fallbackBindings, base.fallbackBindings)
        ? next.fallbackBindings
        : current.fallbackBindings,
    accent: next.accent != base.accent ? next.accent : current.accent,
    cornerRadiusFraction: next.cornerRadiusFraction != base.cornerRadiusFraction
        ? next.cornerRadiusFraction
        : current.cornerRadiusFraction,
    tileAspectRatio: next.tileAspectRatio != base.tileAspectRatio
        ? next.tileAspectRatio
        : current.tileAspectRatio,
    launchTimeout: next.launchTimeout != base.launchTimeout
        ? next.launchTimeout
        : current.launchTimeout,
    closeTimeout: next.closeTimeout != base.closeTimeout
        ? next.closeTimeout
        : current.closeTimeout,
    launcherWorkspace: next.launcherWorkspace != base.launcherWorkspace
        ? next.launcherWorkspace
        : current.launcherWorkspace,
    appWorkspace: next.appWorkspace != base.appWorkspace
        ? next.appWorkspace
        : current.appWorkspace,
    launcherAppId: next.launcherAppId != base.launcherAppId
        ? next.launcherAppId
        : current.launcherAppId,
    userName: next.userName != base.userName ? next.userName : current.userName,
    avatar: next.avatar != base.avatar ? next.avatar : current.avatar,
    // A picture dropped in Settings must leave the configuration: copyWith
    // would otherwise keep the previous path.
    clearAvatar: next.avatar != base.avatar && next.avatar == null,
    showClock: next.showClock != base.showClock
        ? next.showClock
        : current.showClock,
    showNetwork: next.showNetwork != base.showNetwork
        ? next.showNetwork
        : current.showNetwork,
    clockFormat: next.clockFormat != base.clockFormat
        ? next.clockFormat
        : current.clockFormat,
    showDate: next.showDate != base.showDate ? next.showDate : current.showDate,
    showControllerBattery:
        next.showControllerBattery != base.showControllerBattery
        ? next.showControllerBattery
        : current.showControllerBattery,
    overscanSafeAreaFraction:
        next.overscanSafeAreaFraction != base.overscanSafeAreaFraction
        ? next.overscanSafeAreaFraction
        : current.overscanSafeAreaFraction,
    uiScale: next.uiScale != base.uiScale ? next.uiScale : current.uiScale,
    folderSources: setChanged(next.folderSources, base.folderSources)
        ? next.folderSources
        : current.folderSources,
    hiddenEntryIds: setChanged(next.hiddenEntryIds, base.hiddenEntryIds)
        ? next.hiddenEntryIds
        : current.hiddenEntryIds,
    favoriteEntries: listChanged(next.favoriteEntries, base.favoriteEntries)
        ? next.favoriteEntries
        : current.favoriteEntries,
    gameFolders: listChanged(next.gameFolders, base.gameFolders)
        ? next.gameFolders
        : current.gameFolders,
    allSoftwareSort: next.allSoftwareSort != base.allSoftwareSort
        ? next.allSoftwareSort
        : current.allSoftwareSort,
    homeOrder: next.homeOrder != base.homeOrder
        ? next.homeOrder
        : current.homeOrder,
    homeRowLimit: next.homeRowLimit != base.homeRowLimit
        ? next.homeRowLimit
        : current.homeRowLimit,
    exeRunner: next.exeRunner != base.exeRunner
        ? next.exeRunner
        : current.exeRunner,
    language: next.language != base.language ? next.language : current.language,
    soundEffects: next.soundEffects != base.soundEffects
        ? next.soundEffects
        : current.soundEffects,
    soundVolume: next.soundVolume != base.soundVolume
        ? next.soundVolume
        : current.soundVolume,
    soundDevice: next.soundDevice != base.soundDevice
        ? next.soundDevice
        : current.soundDevice,
  );
}

// --- Slices synchrones : invalidations limitées aux propriétés observées -----

/// 🎯 Slice Réglages : limite les invalidations aux changements de Settings.
/// Remplace requireValue par un fallback sûr pour éviter tout crash pendant le boot.
final settingsProvider = Provider<Settings>((ref) {
  return ref.watch(
    configProvider.select(
      (asyncConfig) => asyncConfig.value?.settings ?? const Settings(),
    ),
  );
});

/// Slice utilisée uniquement par l'accueil. Les réglages runtime/input ne
/// reconstruisent pas le shell visuel lorsqu'ils changent.
/// Stable scalar key for input bindings. It avoids restarting/reconfiguring
/// evdev when an unrelated visual setting changes.
final inputBindingsKeyProvider = Provider<String>((ref) {
  final settings = ref.watch(settingsProvider);
  return [settings.guideBinding, ...settings.fallbackBindings].join('\u0000');
});

/// Stable scalar key for set-valued settings. Riverpod select compares the
/// key by value instead of observing a freshly wrapped Set on every snapshot.
final folderSourcesKeyProvider = Provider<String>((ref) {
  final sources = ref.watch(settingsProvider).folderSources.toList()..sort();
  return sources.join('\u0000');
});

/// Same trick for the tiles removed from the home list: the catalogue rebuilds
/// only when the hidden set actually changes.
final hiddenEntryIdsKeyProvider = Provider<String>((ref) {
  final ids = ref.watch(settingsProvider).hiddenEntryIds.toList()..sort();
  return ids.join('\u0000');
});

/// Same trick for the favourites row: the catalogue and the tiles rebuild only
/// when the pinned list — or its order — actually changes.
final favoriteEntriesKeyProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider).favoriteEntries.join('\u0000');
});

/// Same trick for the game folders: the scan reruns only when the list of
/// folders actually changes.
final gameFoldersKeyProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider).gameFolders.join('\u0000');
});

/// Ids pinned into the favourites row, as a set the tile row can query per
/// tile. The cached set only changes when the key above does.
final favoriteEntryIdsProvider = Provider<Set<String>>((ref) {
  ref.watch(favoriteEntriesKeyProvider);
  return ref.read(settingsProvider).favoriteEntries.toSet();
});

final homeSettingsProvider = Provider<Settings>((ref) {
  ref.watch(
    settingsProvider.select(
      (settings) => (
        settings.background,
        settings.cornerRadiusFraction,
        settings.overscanSafeAreaFraction,
        settings.tileAspectRatio,
        settings.uiScale,
        settings.userName,
        settings.showClock,
        settings.showNetwork,
        settings.clockFormat,
        settings.showDate,
        settings.showControllerBattery,
      ),
    ),
  );
  return ref.read(settingsProvider);
});

/// Localisation réactive, sans état global mutable.
final stringsProvider = Provider<AppStrings>((ref) {
  final language = ref.watch(settingsProvider.select((s) => s.language));
  return AppStrings(language);
});

/// 🎯 Thème visuel : recrée le LauncherTheme lorsque l'accent change.
final launcherThemeProvider = Provider<LauncherTheme>((ref) {
  final accent = ref.watch(settingsProvider.select((s) => s.accent));
  return LauncherTheme(accent: accent);
});

/// Alias rétro-compatible pour MaterialApp et les vues.
final themeProvider = launcherThemeProvider;

/// Répertoire racine où chercher les assets et icônes (~/.config/{appName}/).
final assetsRootProvider = Provider<String>((ref) {
  final fullPath = ref.watch(configLoaderProvider).configPath;
  return File(fullPath).parent.path;
});
