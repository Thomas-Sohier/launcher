// Config service layer, Riverpod-wrapped (§10).
//
// [configLoaderProvider] injects the plain [ConfigLoader] I/O service configured
// for ~/.config/{appName}/config.toml. [ConfigNotifier] owns the parsed config
// as async state: it seeds a default file on first run, loads it, and persists
// mutations atomically in place without tearing down the UI tree.

import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';

import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

// Public compatibility export; catalog aggregation is implemented in the
// catalog layer, not in this configuration service.
export 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart'
    show sectionsProvider, catalogSectionsProvider;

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

  /// Réécrit les sections de menu (entrées ajoutées ou retirées à la main) en
  /// gardant les paramètres tels qu'ils sont sur le disque, sauf si
  /// [changeSettings] les modifie dans la même écriture.
  Future<void> saveSections(
    List<MenuSection> Function(List<MenuSection> sections) change, {
    Settings Function(Settings settings)? changeSettings,
  }) {
    return _enqueue(() async {
      final current = state.value;
      if (current == null) return;
      final next = LauncherConfig(
        settings: changeSettings?.call(current.settings) ?? current.settings,
        sections: change(current.sections),
      );
      await _loader.save(next);
      state = AsyncData(next);
    });
  }

  /// Met à jour uniquement les paramètres globaux (Settings) et persiste sur le disque.
  Future<void> saveSettings(Settings newSettings) {
    final base = state.value?.settings;
    if (base == null) return Future<void>.value();
    return _enqueue(() async {
      final current = state.value;
      if (current == null) return;
      final settings = Settings.merge(base, current.settings, newSettings);
      await _loader.save(
        LauncherConfig(settings: settings, sections: current.sections),
      );
      state = AsyncData(
        LauncherConfig(settings: settings, sections: current.sections),
      );
    });
  }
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

/// Raw input bindings: the Guide binding, then the fallbacks. A value list,
/// so a change to an unrelated setting does not reconfigure evdev.
final inputBindingsProvider = Provider<ValueList<String>>((ref) {
  final (guide, fallbacks) = ref.watch(
    settingsProvider.select(
      (s) => (s.guideBinding, ValueList(s.fallbackBindings)),
    ),
  );
  return ValueList([guide, ...fallbacks]);
});

/// Sources grouped into folders on the home screen (`folder_sources`).
final folderSourcesProvider = Provider<ValueSet<String>>((ref) {
  return ValueSet(
    ref.watch(settingsProvider.select((s) => ValueList(s.folderSources))),
  );
});

/// Tiles removed from the home list: the catalogue rebuilds only when the
/// hidden set actually changes.
final hiddenEntryIdsProvider = Provider<ValueSet<String>>((ref) {
  return ValueSet(
    ref.watch(settingsProvider.select((s) => ValueList(s.hiddenEntryIds))),
  );
});

/// Ids pinned into the favourites row, in the order they were added: the
/// catalogue rebuilds only when the pinned list — or its order — changes.
final favoriteEntriesProvider = Provider<ValueList<String>>((ref) {
  return ValueList(
    ref.watch(settingsProvider.select((s) => ValueList(s.favoriteEntries))),
  );
});

/// Game folders scanned for local games: the scan reruns only when the list
/// of folders actually changes.
final gameFoldersProvider = Provider<ValueList<String>>((ref) {
  return ValueList(
    ref.watch(settingsProvider.select((s) => ValueList(s.gameFolders))),
  );
});

/// The same ids as a set the tile row can query per tile.
final favoriteEntryIdsProvider = Provider<ValueSet<String>>((ref) {
  return ValueSet(ref.watch(favoriteEntriesProvider));
});

/// Mise en page de l'accueil (hors barre d'état) : un record compare par
/// valeur, le `Settings` n'est reconstruit que si l'un de ces champs change.
final homeLayoutSettingsProvider = Provider<Settings>((ref) {
  final layout = ref.watch(
    settingsProvider.select(
      (s) => (
        s.background,
        s.cornerRadiusFraction,
        s.overscanSafeAreaFraction,
        s.tileAspectRatio,
        s.uiScale,
      ),
    ),
  );
  return const Settings().copyWith(
    background: layout.$1,
    cornerRadiusFraction: layout.$2,
    overscanSafeAreaFraction: layout.$3,
    tileAspectRatio: layout.$4,
    uiScale: layout.$5,
  );
});

/// Réglages de la barre d'état uniquement (avatar inclus).
final statusBarSettingsProvider = Provider<Settings>((ref) {
  final bar = ref.watch(
    settingsProvider.select(
      (s) => (
        s.userName,
        s.avatar,
        s.showClock,
        s.clockFormat,
        s.showDate,
        s.showNetwork,
        s.showBattery,
        s.showControllerBattery,
      ),
    ),
  );
  return const Settings().copyWith(
    userName: bar.$1,
    avatar: bar.$2,
    showClock: bar.$3,
    clockFormat: bar.$4,
    showDate: bar.$5,
    showNetwork: bar.$6,
    showBattery: bar.$7,
    showControllerBattery: bar.$8,
  );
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
