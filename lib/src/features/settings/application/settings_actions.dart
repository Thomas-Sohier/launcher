// Actions métier de l'écran Settings. Le shell ne fait que router l'intention.

import 'dart:developer' as developer;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';

import 'package:switch_launcher/src/catalog/catalog_provider.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final settingsActionsProvider = Provider<SettingsActions>(SettingsActions.new);

/// Exécute les intentions d'une ligne Settings et centralise leurs erreurs.
/// Cette façade est volontairement indépendante du routage du shell.
class SettingsActions {
  SettingsActions(this.ref);
  final Ref ref;

  InputService get _input => ref.read(inputServiceProvider);
  void _toast(String text) => ref.read(toastProvider.notifier).show(text);

  Future<void> execute(SettingsRowAction action) async {
    switch (action) {
      case SettingsRowAction.reassignGuide:
        _input.learnNext();
        ref.read(settingsNavProvider.notifier).setLearning(true);
      case SettingsRowAction.cycleLanguage:
        final settings = ref.read(settingsProvider);
        const choices = ['auto', 'fr', 'en'];
        final index = choices.indexOf(settings.language);
        final language = choices[(index + 1) % choices.length];
        await _save(
          settings.copyWith(language: language),
          'Language: $language',
        );
      case SettingsRowAction.cycleAccent:
        final settings = ref.read(settingsProvider);
        final next = nextAccentChoice(settings.accent);
        await _save(
          settings.copyWith(accent: next.color),
          'Accent colour: ${next.label}',
        );
      case SettingsRowAction.cycleTileRatio:
        final settings = ref.read(settingsProvider);
        final next = nextTileRatioChoice(settings.tileAspectRatio);
        await _save(
          settings.copyWith(tileAspectRatio: next.ratio),
          'Tile shape: ${next.label}',
        );
      case SettingsRowAction.toggleSoundEffects:
        final settings = ref.read(settingsProvider);
        final enabled = !settings.soundEffects;
        await _save(
          settings.copyWith(soundEffects: enabled),
          'Sound effects: ${enabled ? 'on' : 'off'}',
        );
      case SettingsRowAction.cycleFolderSources:
        await _cycleFolderSources();
      case SettingsRowAction.discoverMoonlightHost:
        await _discoverHost();
      case SettingsRowAction.pairMoonlightHost:
        await _pairHost();
      case SettingsRowAction.cycleMoonlightHost:
        await _cycleHost();
      case SettingsRowAction.cycleMoonlightProfile:
        await _cycleProfile();
      case SettingsRowAction.cycleMoonlightApplication:
        await _cycleApplication();
      case SettingsRowAction.refreshMoonlightCatalog:
        ref.invalidate(moonlightApplicationsProvider);
        ref.invalidate(moonlightCatalogProvider);
        _toast('Refreshing Moonlight applications…');
      case SettingsRowAction.cycleMoonlightCodec:
        await _cycleMoonlightOption(MoonlightStreamOption.codec);
      case SettingsRowAction.toggleMoonlightHdr:
        await _cycleMoonlightOption(MoonlightStreamOption.hdr);
      case SettingsRowAction.cycleMoonlightRotation:
        await _cycleMoonlightOption(MoonlightStreamOption.rotation);
      case SettingsRowAction.cycleMoonlightRemote:
        await _cycleMoonlightOption(MoonlightStreamOption.remote);
      case SettingsRowAction.toggleMoonlightLocalAudio:
        await _cycleMoonlightOption(MoonlightStreamOption.localAudio);
      case SettingsRowAction.cycleMoonlightSurround:
        await _cycleMoonlightOption(MoonlightStreamOption.surround);
      case SettingsRowAction.toggleMoonlightGameSettings:
        await _cycleMoonlightOption(MoonlightStreamOption.gameSettings);
      case SettingsRowAction.toggleMoonlightUnsupported:
        await _cycleMoonlightOption(MoonlightStreamOption.unsupported);
      case SettingsRowAction.toggleMoonlightQuitAfter:
        await _cycleMoonlightOption(MoonlightStreamOption.quitAfter);
      case SettingsRowAction.toggleMoonlightViewOnly:
        await _cycleMoonlightOption(MoonlightStreamOption.viewOnly);
      case SettingsRowAction.toggleMoonlightMouseEmulation:
        await _cycleMoonlightOption(MoonlightStreamOption.mouseEmulation);
      case SettingsRowAction.toggleMoonlightWindowed:
        await _cycleMoonlightOption(MoonlightStreamOption.windowed);
      case SettingsRowAction.cycleMoonlightPlatform:
        await _cycleMoonlightOption(MoonlightStreamOption.platform);
      case SettingsRowAction.cycleMoonlightLogLevel:
        await _cycleMoonlightOption(MoonlightStreamOption.logLevel);
    }
  }

  Future<void> learned(Binding learned) async {
    if (!ref.read(settingsNavProvider).learning) return;
    await _persistLearned(learned, clearSettingsLearning: true);
  }

  /// Persiste un nouveau bouton Guide appris depuis une autre page que Settings.
  Future<void> learnGuide(Binding learned) =>
      _persistLearned(learned, clearSettingsLearning: false);

  Future<void> _persistLearned(
    Binding learned, {
    required bool clearSettingsLearning,
  }) async {
    final settings = ref.read(settingsProvider);
    final fallback = <Binding>[];
    for (final raw in settings.fallbackBindings) {
      try {
        fallback.add(Binding.decode(raw));
      } catch (error) {
        developer.log(
          'Skipping malformed fallback: "$raw"',
          name: 'SettingsActions',
          error: error,
        );
      }
    }
    _input.setBindings([learned, ...fallback]);
    try {
      await ref.read(configProvider.notifier).saveGuideBinding(learned);
      _toast('Guide set to: ${learned.describe()}');
    } catch (error) {
      _toast('Guide learned but could not be saved: $error');
    } finally {
      if (clearSettingsLearning) {
        ref.read(settingsNavProvider.notifier).setLearning(false);
      }
    }
  }

  Future<void> _save(Settings settings, String confirmation) async {
    try {
      await ref.read(configProvider.notifier).saveSettings(settings);
      _toast(confirmation);
    } catch (error) {
      _toast('Could not save setting: $error');
    }
  }

  Future<void> _cycleFolderSources() async {
    final settings = ref.read(settingsProvider);
    const choices = <Set<String>>[
      {},
      {'local'},
      {'moonlight'},
      {'local', 'moonlight'},
    ];
    final known = settings.folderSources
        .where((source) => source == 'local' || source == 'moonlight')
        .toSet();
    final current = choices.indexWhere((choice) => setEquals(choice, known));
    final nextIndex = (current + 1) % choices.length;
    final unknown = settings.folderSources.where(
      (source) => source != 'local' && source != 'moonlight',
    );
    await _save(
      settings.copyWith(folderSources: {...unknown, ...choices[nextIndex]}),
      'Organisation en dossiers : ${['Aucun', 'PC local', 'Moonlight', 'Les deux'][nextIndex]}',
    );
  }

  Future<void> _discoverHost() async {
    _toast('Searching for Sunshine…');
    try {
      final host = await ref
          .read(moonlightSettingsProvider.notifier)
          .discoverHost();
      _toast(
        host == null
            ? 'No Sunshine host found'
            : 'Sunshine host found: ${host.name}',
      );
    } catch (error) {
      _toast('Moonlight discovery failed: $error');
    }
  }

  Future<void> _pairHost() async {
    final config = ref.read(moonlightSettingsProvider).value;
    final host = config?.selectedHost;
    if (host == null) {
      _toast('Discover or select a Sunshine host first');
      return;
    }
    final pin = Random.secure().nextInt(10000).toString().padLeft(4, '0');
    final navigation = ref.read(settingsNavProvider.notifier);
    navigation.setPairingPin(pin);
    try {
      await ref.read(moonlightSettingsProvider.notifier).pairSelectedHost(pin);
      _toast('Moonlight paired successfully');
    } catch (error) {
      _toast('Moonlight pairing failed: $error');
    } finally {
      navigation.setPairingPin(null);
    }
  }

  Future<void> _cycleHost() async {
    try {
      final name = await ref
          .read(moonlightSettingsProvider.notifier)
          .nextHost();
      _toast(
        name == null
            ? 'Add a host to moonlight.toml first'
            : 'Moonlight host: $name',
      );
    } catch (error) {
      _toast('Could not save Moonlight host: $error');
    }
  }

  Future<void> _cycleProfile() async {
    try {
      final label = await ref
          .read(moonlightSettingsProvider.notifier)
          .nextProfile();
      if (label != null) _toast('Stream quality: $label');
    } catch (error) {
      _toast('Could not save Moonlight profile: $error');
    }
  }

  Future<void> _cycleApplication() async {
    try {
      final config = ref.read(moonlightSettingsProvider).value;
      final host = config?.selectedHost;
      if (host == null) {
        _toast('Select a Sunshine host first');
        return;
      }
      final apps = await ref
          .read(moonlightHelperClientProvider)
          .applications(host.address);
      final title = await ref
          .read(moonlightSettingsProvider.notifier)
          .selectApplication(apps);
      if (title != null) _toast('Moonlight application: $title');
    } catch (error) {
      _toast('Could not load applications: $error');
    }
  }

  Future<void> _cycleMoonlightOption(MoonlightStreamOption option) async {
    try {
      await ref
          .read(moonlightSettingsProvider.notifier)
          .cycleStreamOption(option);
      _toast('Moonlight option updated');
    } catch (error) {
      _toast('Could not save Moonlight option: $error');
    }
  }
}
