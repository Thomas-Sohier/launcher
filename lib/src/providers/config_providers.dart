// Config service layer, Riverpod-wrapped (§10).
//
// [configLoaderProvider] injects the plain [ConfigLoader] I/O service configured
// for ~/.config/{appName}/config.toml. [ConfigNotifier] owns the parsed config
// as async state: it seeds a default file on first run, loads it, and persists
// mutations atomically in place without tearing down the UI tree.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/home/models/home_layout.dart';
import 'package:switch_launcher/src/features/home/models/status_bar_prefs.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

// Public compatibility export; catalog aggregation is implemented in the
// catalog layer, not in this configuration service.
export 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart'
    show catalogSectionsProvider, sectionsProvider;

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

  /// Dernière configuration publiée par une écriture ou une relecture : les
  /// écritures encore en file en partent si le notifier est disposé.
  LauncherConfig? _published;

  void _publish(LauncherConfig config) {
    _published = config;
    if (ref.mounted) state = AsyncData(config);
  }

  /// La configuration en cours ; [requested], lue à la demande, sert de repli
  /// une fois le notifier disposé.
  LauncherConfig? _current(LauncherConfig? requested) =>
      ref.mounted ? state.value : _published ?? requested;

  /// Pourquoi la configuration du disque n'a pas servi au démarrage ; nul si
  /// elle a été lue. Le shell l'annonce une fois l'interface affichée.
  Object? get startupError => _startupError;
  Object? _startupError;

  @override
  Future<LauncherConfig> build() async {
    _startupError = null;
    _published = null;
    final loader = _loader;
    LauncherConfig config;
    try {
      // 1. Initialise le fichier par défaut si inexistant dans ~/.config/{appName}/
      await loader.seedIfMissing(kDefaultConfig);

      // 2. Charge et parse le fichier TOML
      config = await loader.load();
    } catch (e, st) {
      // Une faute dans le fichier ne doit pas empêcher le kiosk de démarrer.
      Log.config.severe('config unusable, starting with the defaults', e, st);
      _startupError = e;
      config = LauncherConfig(settings: const Settings(), sections: const []);
    }

    // 3. Recharge à chaud les modifications faites hors du launcher.
    if (ref.mounted) _watchFile();
    return config;
  }

  /// Délai sans nouvel événement avant de relire : un éditeur écrit souvent
  /// en plusieurs fois (troncature, écriture, renommage).
  static const reloadDebounce = Duration(milliseconds: 300);

  void _watchFile() {
    Timer? debounce;
    final subscription = _loader.changes().listen((_) {
      debounce?.cancel();
      debounce = Timer(reloadDebounce, () => unawaited(reloadIfChanged()));
    }, onError: (Object e) => Log.config.warning('config watch failed: $e'));
    ref.onDispose(() {
      debounce?.cancel();
      unawaited(subscription.cancel());
    });
  }

  /// Relit le fichier s'il a été modifié hors du launcher. Un fichier invalide
  /// ne remplace pas la configuration en cours : un toast d'erreur le dit.
  Future<void> reloadIfChanged() => _enqueue(() async {
    if (!ref.mounted) return;
    try {
      final loaded = await _loader.loadIfChanged();
      if (loaded == null || !ref.mounted) return;
      Log.config.info('config reloaded after an outside edit');
      _publish(loaded);
      final strings = AppStrings(loaded.settings.language);
      _toast(strings.text('Configuration reloaded'), ToastSeverity.info);
    } catch (e) {
      Log.config.warning('config not reloaded: $e');
      if (!ref.mounted) return;
      // stringsProvider dérive de cette configuration : la lire d'ici serait
      // une dépendance circulaire.
      final strings = AppStrings(state.value?.settings.language ?? 'auto');
      _toast(
        strings.labelled('Configuration not reloaded', '$e'.split('\n').first),
        ToastSeverity.error,
      );
    }
  });

  void _toast(String message, ToastSeverity severity) {
    if (!ref.mounted) return;
    ref.read(toastProvider.notifier).show(message, severity: severity);
  }

  /// Recharge manuellement la configuration depuis le disque (ex: après modif externe).
  Future<void> reload() {
    final loader = _loader;
    return _enqueue(() async {
      Log.config.info('config reload requested');
      _publish(await loader.load());
    });
  }

  /// Persiste le nouveau mapping Guide de façon ciblée (préserve les commentaires TOML).
  Future<void> saveGuideBinding(Binding learned) {
    final encoded = learned.encode();
    final loader = _loader;
    final requested = state.value;
    return _enqueue(() async {
      await loader.saveGuideBinding(encoded);
      final current = _current(requested);
      if (current != null) _publish(current.withGuideBinding(encoded));
    });
  }

  /// Sauvegarde complète de la configuration (settings + menus) avec écriture atomique.
  Future<void> saveConfig(LauncherConfig newConfig) {
    final loader = _loader;
    return _enqueue(() async {
      try {
        await loader.save(newConfig);
        _publish(newConfig);
      } catch (e, st) {
        Log.config.severe(
          'Failed to save config to ${loader.configPath}',
          e,
          st,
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
    final loader = _loader;
    final requested = state.value;
    return _enqueue(() async {
      final current = _current(requested);
      if (current == null) return;
      final next = LauncherConfig(
        settings: changeSettings?.call(current.settings) ?? current.settings,
        sections: change(current.sections),
      );
      await loader.save(next);
      _publish(next);
    });
  }

  /// Met à jour uniquement les paramètres globaux (Settings) et persiste sur le disque.
  Future<void> saveSettings(Settings newSettings) {
    final requested = state.value;
    if (requested == null) return Future<void>.value();
    final loader = _loader;
    return _enqueue(() async {
      final current = _current(requested);
      if (current == null) return;
      final settings = Settings.merge(
        requested.settings,
        current.settings,
        newSettings,
      );
      final next = current.withSettings(settings);
      await loader.save(next);
      _publish(next);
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
    ref.watch(settingsProvider.select((s) => ValueList(s.home.folderSources))),
  );
});

/// Tiles removed from the home list: the catalogue rebuilds only when the
/// hidden set actually changes.
final hiddenEntryIdsProvider = Provider<ValueSet<String>>((ref) {
  return ValueSet(
    ref.watch(settingsProvider.select((s) => ValueList(s.home.hiddenEntryIds))),
  );
});

/// Ids pinned into the favourites row, in the order they were added: the
/// catalogue rebuilds only when the pinned list — or its order — changes.
final favoriteEntriesProvider = Provider<ValueList<String>>((ref) {
  return ValueList(
    ref.watch(
      settingsProvider.select((s) => ValueList(s.home.favoriteEntries)),
    ),
  );
});

/// Game folders scanned for local games: the scan reruns only when the list
/// of folders actually changes.
final gameFoldersProvider = Provider<ValueList<String>>((ref) {
  return ValueList(
    ref.watch(settingsProvider.select((s) => ValueList(s.sources.gameFolders))),
  );
});

/// The same ids as a set the tile row can query per tile.
final favoriteEntryIdsProvider = Provider<ValueSet<String>>((ref) {
  return ValueSet(ref.watch(favoriteEntriesProvider));
});

/// Mise en page de l'accueil (hors barre d'état), comparée par valeur.
final homeLayoutProvider = Provider<HomeLayout>(
  (ref) => ref.watch(settingsProvider.select(HomeLayout.fromSettings)),
);

/// Réglages de la barre d'état uniquement (avatar inclus).
final statusBarPrefsProvider = Provider<StatusBarPrefs>(
  (ref) => ref.watch(settingsProvider.select(StatusBarPrefs.fromSettings)),
);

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
