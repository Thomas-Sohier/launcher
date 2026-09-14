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

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/catalog/catalog_organizer.dart';
import 'package:switch_launcher/src/catalog/catalog_provider.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

/// Configuration par défaut injectée à la première exécution si aucun fichier n'existe.
const String kDefaultConfig = '''
[settings]
user_name = "Kiosk"
accent = "#00E5FF"
guide_binding = "GAMEPAD_BTN_MODE"
launcher_app_id = "switch-launcher"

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
final configProvider =
    AsyncNotifierProvider<ConfigNotifier, LauncherConfig>(ConfigNotifier.new);

class ConfigNotifier extends AsyncNotifier<LauncherConfig> {
  ConfigLoader get _loader => ref.read(configLoaderProvider);

  @override
  Future<LauncherConfig> build() async {
    // 1. Initialise le fichier par défaut si inexistant dans ~/.config/{appName}/
    await _loader.seedIfMissing(kDefaultConfig);

    // 2. Charge et parse le fichier TOML
    return _loader.load();
  }

  /// Recharge manuellement la configuration depuis le disque (ex: après modif externe).
  Future<void> reload() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _loader.load());
  }

  /// Persiste le nouveau mapping Guide de façon ciblée (préserve les commentaires TOML).
  Future<void> saveGuideBinding(Binding learned) async {
    final encoded = learned.encode();

    // Écriture atomique dans ~/.config/{appName}/config.toml
    await _loader.saveGuideBinding(encoded);

    final current = state.value;
    if (current == null) return;

    // Mise à jour synchrone de l'état en mémoire sans relire tout le fichier
    state = AsyncData(current.withGuideBinding(encoded));
  }

  /// Sauvegarde complète de la configuration (settings + menus) avec écriture atomique.
  Future<void> saveConfig(LauncherConfig newConfig) async {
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
  }

  /// Met à jour uniquement les paramètres globaux (Settings) et persiste sur le disque.
  Future<void> saveSettings(Settings newSettings) async {
    final current = state.value;
    if (current == null) return;

    final updatedConfig = LauncherConfig(
      settings: newSettings,
      sections: current.sections,
    );
    await saveConfig(updatedConfig);
  }
}

// --- Slices synchrones haute performance (Zero-Rebuild Guarantees) -----------

/// 🎯 Slice Réglages : Ne notifie QUE si un champ de Settings change.
/// Remplace requireValue par un fallback sûr pour éviter tout crash pendant le boot.
final settingsProvider = Provider<Settings>((ref) {
  return ref.watch(
    configProvider.select(
      (asyncConfig) => asyncConfig.value?.settings ?? const Settings(),
    ),
  );
});

/// 🎯 Slice Jeux/Apps : Ne notifie QUE si la liste des sections change.
/// Remapper une touche ou modifier la couleur d'accent n'invalidera JAMAIS la grille de jeux.
final sectionsProvider = Provider<List<CatalogSection>>((ref) {
  final configured = ref.watch(configProvider.select(
    (config) => config.value?.sections ?? const <MenuSection>[],
  ));
  final local = configured
      .map((section) => CatalogApplicationSection(
            name: section.name,
            entries: section.entries
                .map((entry) => CatalogApplicationAdapter(
                      namespace: 'local',
                      sourceId: entry.id,
                      title: entry.title,
                      subtitle: entry.subtitle,
                      badge: entry.badge,
                      artwork: entry.artwork,
                      launchSpec: entry.launchSpec,
                    ))
                .toList(growable: false),
          ))
      .toList(growable: false);
  final remote =
      ref.watch(moonlightCatalogProvider).value ?? const <CatalogApplication>[];
  final folderSources =
      ref.watch(settingsProvider.select((s) => s.folderSources));
  if (!folderSources.contains('local') &&
      !folderSources.contains('moonlight')) {
    return [
      ...local,
      if (remote.isNotEmpty)
        CatalogApplicationSection(name: 'Moonlight', entries: remote),
    ];
  }
  final applications = <CatalogApplication>[
    for (final section in local)
      ...section.entries.whereType<CatalogApplication>(),
    ...remote,
  ];
  final nodes = CatalogOrganizer(folderSources).organize(applications);
  return [CatalogNodeSection(name: 'Accueil', entries: nodes)];
});

/// Localisation réactive, sans état global mutable.
final stringsProvider = Provider<AppStrings>((ref) {
  final language = ref.watch(settingsProvider.select((s) => s.language));
  return AppStrings(language);
});

/// 🎯 Thème visuel : Ne recrée le LauncherTheme que si la couleur d'accent change.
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
