// Controller/keyboard input handler for the unified Game Configuration page.
// Direct ←/→ adjustment matches the Quick Menu interaction model.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

class GameConfigInput extends ShellInput {
  GameConfigInput(super.ref, this._routes);

  final ShellRoutes _routes;

  void handle(NavKey key, {void Function()? onBack}) {
    final nav = ref.read(gameConfigNavProvider);
    final notifier = ref.read(gameConfigNavProvider.notifier);

    switch (key) {
      case NavKey.up:
        cursor(moved: notifier.up());
        return;
      case NavKey.down:
        cursor(moved: notifier.down());
        return;
      case NavKey.l2:
        cursor(moved: notifier.pageUp());
        return;
      case NavKey.r2:
        cursor(moved: notifier.pageDown());
        return;
      case NavKey.l:
        cursor(moved: notifier.previousCategory());
        return;
      case NavKey.r:
        cursor(moved: notifier.nextCategory());
        return;
      default:
        break;
    }

    if (!nav.onContent) {
      switch (key) {
        case NavKey.right || NavKey.a:
          cursor(moved: notifier.enterContent());
        case NavKey.b:
          sfx(SoundEffect.back);
          if (onBack != null) {
            onBack();
          } else {
            _routes.leaveGameConfig();
          }
        default:
          break;
      }
      return;
    }

    final items = ref.read(gameConfigCategoryItemsProvider);
    final item = items.elementAtOrNull(nav.rowIndex);

    switch (key) {
      case NavKey.left:
        _adjust(nav, item, -1);
      case NavKey.right:
        _adjust(nav, item, 1);
      case NavKey.a:
        _activate(nav, item);
      case NavKey.y:
        if (nav.mode.isGlobal) {
          _togglePin(item);
        } else {
          _resetCurrentRow(nav, item);
        }
      case NavKey.x:
        if (!nav.mode.isGlobal) _resetAll(nav);
      case NavKey.plus || NavKey.minus:
        _showHelp(item);
      case NavKey.b:
        sfx(SoundEffect.back);
        notifier.leaveContent();
      default:
        break;
    }
  }

  /// Direct selection of a performance mode segment (from touch).
  void selectPerformanceMode(String profileId) {
    final nav = ref.read(gameConfigNavProvider);
    ref
        .read(gameConfigNavProvider.notifier)
        .focusItem(
          (i) =>
              i is GameConfigPerfItem &&
              i.field == PerfField.performanceProfile,
        );
    sfx(SoundEffect.move);
    run(_saveField(nav.mode.game?.id, PerfField.performanceProfile, profileId));
  }

  int get _physicalCores =>
      ref.read(cpuTopologyProvider).value?.physicalCoreCount ?? 0;

  GamePerfProfile _effectiveProfile(PerfProfiles profiles, String? gameId) =>
      gameId == null
      ? profiles.activeGlobal
      : profiles.resolveConfigForGame(gameId);

  bool _isItemEnabled(
    GameConfigNavState nav,
    GameConfigItem item,
    PerfProfiles profiles,
  ) {
    final game = nav.mode.game;
    final effective = _effectiveProfile(profiles, game?.id);
    final override = game == null ? null : profiles.apps[game.id];
    final hasOverrides =
        override != null &&
        override.enabled &&
        (!override.isEmpty || override.enhancements.isNotEmpty);
    final missing = ref.read(missingEnhancementsProvider);
    final ValueMap<String, String>? obstacles = game == null
        ? null
        : ref.read(gameConfigObstaclesProvider(game)).value;
    return isGameConfigItemEnabled(
      item: item,
      effectiveProfile: effective,
      effectiveEnhancements: EnhancementValues(effective.enhancements),
      missing: missing,
      obstacles: obstacles ?? const <String, String>{},
      hasOverrides: hasOverrides,
      isSteamGame: game?.launchSpec.steamAppId != null,
    );
  }

  List<Object?> _choicesFor(
    GameConfigItem item,
    bool isGlobal,
  ) => switch (item) {
    GameConfigPerfItem(:final field) => perfFieldChoices(
      field,
      physicalCores: _physicalCores,
      isGlobal: isGlobal,
      hardware: ref.read(quickSettingsProvider),
    ),
    GameConfigEnhancementItem(:final option) => [
      for (final c in option.choices) c.id,
    ],
    GameConfigControllerTargetItem() => [null, ...GamepadTarget.values],
    GameConfigGyroModeItem() => [null, ...GyroMode.values],
    GameConfigGyroActivationItem() => GyroActivation.values,
    GameConfigGyroSensitivityItem() => GyroConfig.sensitivityChoices,
    GameConfigGyroInvertYItem() => const [false, true],
    GameConfigPaddleItem() => [null, ...ControllerProfile.targetButtonChoices],
    GameConfigEnhancementStatusItem() || GameConfigResetAllItem() => const [],
  };

  void _adjust(GameConfigNavState nav, GameConfigItem? item, int delta) {
    if (item == null) {
      sfx(SoundEffect.boundary);
      return;
    }
    final profiles = ref.read(perfProfilesProvider).value ?? PerfProfiles.empty;
    if (!_isItemEnabled(nav, item, profiles)) {
      sfx(SoundEffect.boundary);
      return;
    }
    final choices = _choicesFor(item, nav.mode.isGlobal);
    if (choices.isEmpty) {
      sfx(SoundEffect.boundary);
      return;
    }
    final gameId = nav.mode.game?.id;
    final effective = _effectiveProfile(profiles, gameId);
    final controllerProfiles = ref.read(controllerProfilesProvider);
    final own = controllerProfiles.of(gameId);
    final effectiveGyro = controllerProfiles.gyroFor(gameId);
    final current = switch (item) {
      GameConfigPerfItem(:final field) => effective.valueOf(field),
      GameConfigEnhancementItem(:final option) =>
        effective.enhancements[option.key] ?? option.initial,
      GameConfigControllerTargetItem() => own.targetGamepad,
      GameConfigGyroModeItem() => own.gyro?.mode,
      GameConfigGyroActivationItem() => effectiveGyro.activation,
      GameConfigGyroSensitivityItem() => effectiveGyro.sensitivityPercent,
      GameConfigGyroInvertYItem() => effectiveGyro.invertY,
      GameConfigPaddleItem(:final paddle) => own.paddleMappings[paddle],
      _ => null,
    };
    var idx = choices.indexOf(current);
    if (idx < 0) idx = 0;
    final nextIdx = (idx + delta).clamp(0, choices.length - 1);
    if (nextIdx == idx) {
      sfx(SoundEffect.boundary);
      return;
    }
    final nextValue = choices[nextIdx];
    sfx(SoundEffect.move);
    switch (item) {
      case GameConfigPerfItem(:final field):
        run(_saveField(gameId, field, nextValue));
      case GameConfigEnhancementItem(:final option):
        run(_saveEnhancement(gameId, option, nextValue as String));
      case GameConfigControllerTargetItem():
        run(_controller.setTarget(gameId, nextValue as GamepadTarget?));
      case GameConfigGyroModeItem():
        final nextMode = nextValue as GyroMode?;
        final nextConfig = nextMode == null
            ? null
            : effectiveGyro.copyWith(mode: nextMode);
        _saveGyro(gameId, nextConfig);
      case GameConfigGyroActivationItem():
        final nextActivation = nextValue as GyroActivation;
        _saveGyro(gameId, effectiveGyro.copyWith(activation: nextActivation));
      case GameConfigGyroSensitivityItem():
        final nextSens = nextValue as int;
        _saveGyro(gameId, effectiveGyro.copyWith(sensitivityPercent: nextSens));
      case GameConfigGyroInvertYItem():
        final nextInvert = nextValue as bool;
        _saveGyro(gameId, effectiveGyro.copyWith(invertY: nextInvert));
      case GameConfigPaddleItem(:final paddle):
        run(_controller.setPaddle(gameId, paddle, nextValue as String?));
      case GameConfigEnhancementStatusItem() || GameConfigResetAllItem():
        break;
    }
  }

  void _activate(GameConfigNavState nav, GameConfigItem? item) {
    if (item == null) {
      sfx(SoundEffect.boundary);
      return;
    }
    final gameId = nav.mode.game?.id;
    final profiles = ref.read(perfProfilesProvider).value ?? PerfProfiles.empty;
    final missing = ref.read(missingEnhancementsProvider);

    switch (item) {
      case GameConfigEnhancementStatusItem():
        _showHelp(item);
      case GameConfigResetAllItem():
        _resetAll(nav);
      case GameConfigEnhancementItem(:final option)
          when option.isMissing(missing):
        _showHelp(item);
      case GameConfigEnhancementItem(:final option) when option.isToggle:
        if (!_isItemEnabled(nav, item, profiles)) {
          sfx(SoundEffect.boundary);
          return;
        }
        final effective = _effectiveProfile(profiles, gameId);
        final current = effective.enhancements[option.key] ?? option.initial;
        final next = current == 'on' ? 'off' : 'on';
        sfx(SoundEffect.select);
        run(_saveEnhancement(gameId, option, next));
      case GameConfigPerfItem(:final field)
          when field == PerfField.cpuBoost ||
              field == PerfField.smtEnabled ||
              field == PerfField.allowTearing:
        if (!_isItemEnabled(nav, item, profiles)) {
          sfx(SoundEffect.boundary);
          return;
        }
        final effective = _effectiveProfile(profiles, gameId);
        final current = effective.valueOf(field) as bool?;
        final next = switch (current) {
          null => true,
          true => false,
          false => null,
        };
        sfx(SoundEffect.select);
        run(_saveField(gameId, field, next));
      case GameConfigGyroInvertYItem():
        final gyro = ref.read(controllerProfilesProvider).gyroFor(gameId);
        sfx(SoundEffect.select);
        _saveGyro(gameId, gyro.copyWith(invertY: !gyro.invertY));
      case GameConfigPerfItem() ||
          GameConfigEnhancementItem() ||
          GameConfigControllerTargetItem() ||
          GameConfigGyroModeItem() ||
          GameConfigGyroActivationItem() ||
          GameConfigGyroSensitivityItem() ||
          GameConfigPaddleItem():
        _showHelp(item);
    }
  }

  void _togglePin(GameConfigItem? item) {
    if (item is! GameConfigEnhancementItem) {
      sfx(SoundEffect.boundary);
      return;
    }
    final missing = ref.read(missingEnhancementsProvider);
    if (item.option.isMissing(missing)) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.select);
    run(ref.read(settingsActionsProvider).toggleQuickPin(item.option));
  }

  void _resetCurrentRow(GameConfigNavState nav, GameConfigItem? item) {
    final gameId = nav.mode.game?.id;
    if (gameId == null || item == null) return;
    final repo = ref.read(perfProfilesProvider.notifier);
    switch (item) {
      case GameConfigPerfItem(:final field):
        sfx(SoundEffect.select);
        run(
          repo
              .clearGameField(gameId, field)
              .then((_) => _applyLive(gameId, fields: {field})),
        );
        say('Reset to global default');
      case GameConfigEnhancementItem(:final option):
        sfx(SoundEffect.select);
        run(_resetEnhancement(gameId, option));
        say('Reset to global default');
      case GameConfigControllerTargetItem():
        sfx(SoundEffect.select);
        run(_controller.setTarget(gameId, null));
        say('Reset to global default');
      case GameConfigGyroModeItem() ||
          GameConfigGyroActivationItem() ||
          GameConfigGyroSensitivityItem() ||
          GameConfigGyroInvertYItem():
        sfx(SoundEffect.select);
        _saveGyro(gameId, null);
        say('Reset to global default');
      case GameConfigPaddleItem(:final paddle):
        sfx(SoundEffect.select);
        run(_controller.setPaddle(gameId, paddle, null));
        say('Reset to global default');
      case GameConfigEnhancementStatusItem() || GameConfigResetAllItem():
        break;
    }
  }

  void _resetAll(GameConfigNavState nav) {
    final gameId = nav.mode.game?.id;
    if (gameId == null) return;
    sfx(SoundEffect.select);
    final repo = ref.read(perfProfilesProvider.notifier);
    final controllerRepo = ref.read(controllerProfilesProvider.notifier);
    run(
      repo.resetApp(gameId).then((_) async {
        await controllerRepo.resetApp(gameId);
        await _applyLive(gameId);
        await _controller.apply(gameId);
        await _refreshEnhancements();
      }),
    );
    say('Overrides reset to global defaults');
  }

  ControllerProfileEditor get _controller =>
      ref.read(controllerProfileEditorProvider);

  void _saveGyro(String? gameId, GyroConfig? config) =>
      run(_controller.setGyro(gameId, config));

  void _showHelp(GameConfigItem? item) {
    if (item == null) {
      sfx(SoundEffect.boundary);
      return;
    }
    final missing = ref.read(missingEnhancementsProvider);
    final help = switch (item) {
      GameConfigPerfItem(:final field) => perfFieldHelp(field),
      GameConfigEnhancementItem(:final option) => enhancementOptionHelp(
        option,
        missing,
      ),
      GameConfigEnhancementStatusItem(:final system) => enhancementSystemHelp(
        system,
        missing,
      ),
      GameConfigControllerTargetItem() ||
      GameConfigGyroModeItem() ||
      GameConfigGyroActivationItem() ||
      GameConfigGyroSensitivityItem() ||
      GameConfigGyroInvertYItem() ||
      GameConfigPaddleItem() ||
      GameConfigResetAllItem() => null,
    };
    if (help == null) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.menuOpen);
    modal.show(help);
  }

  bool get _hasActiveGame {
    final ctrl = lifecycle;
    return ctrl != null &&
        ctrl.hasActive &&
        ctrl.guideState != GuideSessionState.retained;
  }

  void _reportFailedFields(List<PerfField> failed) {
    final labels = failed
        .map((f) => strings.text(perfFieldLabel(f)))
        .join(', ');
    error(strings.labelled('Could not change the setting', labels));
  }

  Future<void> _saveField(
    String? gameId,
    PerfField field,
    Object? value,
  ) async {
    final repo = ref.read(perfProfilesProvider.notifier);
    if (gameId == null) {
      await repo.setGlobalField(field, value);
      if (!_hasActiveGame) {
        final failed = await ref
            .read(perfProfileApplierProvider)
            .applyHomeField(field, value);
        if (failed.isNotEmpty) _reportFailedFields(failed);
      }
      return;
    }
    await repo.setGameField(gameId, field, value);
    await _applyLive(gameId, fields: {field}, manualOverride: value != null);
  }

  Future<void> _saveEnhancement(
    String? gameId,
    EnhancementOption option,
    String value,
  ) async {
    final repo = ref.read(perfProfilesProvider.notifier);
    final profiles = await ref.read(perfProfilesProvider.future);
    final previousGlobal = profiles.global;
    final previousApp = gameId == null ? null : profiles.apps[gameId];
    if (gameId == null) {
      await repo.setGlobalEnhancement(option.key, value);
    } else {
      await repo.setGameEnhancement(gameId, option.key, value);
    }
    final refreshed = await _refreshEnhancements(
      option: option,
      gameId: gameId,
    );
    if (!refreshed) {
      await _rollbackEnhancement(
        repo,
        gameId: gameId,
        previousGlobal: previousGlobal,
        previousApp: previousApp,
      );
    }
  }

  Future<void> _resetEnhancement(
    String gameId,
    EnhancementOption option,
  ) async {
    final repo = ref.read(perfProfilesProvider.notifier);
    final profiles = await ref.read(perfProfilesProvider.future);
    final previousApp = profiles.apps[gameId];
    await repo.clearGameEnhancement(gameId, option.key);
    final refreshed = await _refreshEnhancements(
      option: option,
      gameId: gameId,
    );
    if (!refreshed) {
      await _rollbackEnhancement(
        repo,
        gameId: gameId,
        previousGlobal: profiles.global,
        previousApp: previousApp,
      );
    }
  }

  Future<void> _rollbackEnhancement(
    PerfProfilesNotifier repo, {
    required String? gameId,
    required GamePerfProfile previousGlobal,
    required GamePerfProfile? previousApp,
  }) async {
    if (gameId == null) {
      await repo.setGlobal(previousGlobal);
    } else if (previousApp != null) {
      await repo.setApp(gameId, previousApp);
    } else {
      await repo.resetApp(gameId);
    }
  }

  Future<void> _applyLive(
    String gameId, {
    Set<PerfField>? fields,
    bool manualOverride = false,
  }) async {
    final running = lifecycle?.snapshot.applicationId;
    if (running != gameId) return;
    final failed = await ref
        .read(perfProfileApplierProvider)
        .reapply(gameId, fields: fields, manualOverride: manualOverride);
    if (failed.isNotEmpty) _reportFailedFields(failed);
  }

  Future<bool> _refreshEnhancements({
    EnhancementOption? option,
    String? gameId,
  }) async {
    final session = ref.read(enhancementSessionProvider);
    final loadedForGame =
        option != null &&
        gameId != null &&
        session.isLoaded(enhancementOf(option), gameId);
    if (option != null && !option.live && !loadedForGame) return true;
    try {
      await session.refresh();
      return true;
    } on EnhancementException catch (error) {
      this.error(strings.text(error.message));
      return false;
    }
  }
}
