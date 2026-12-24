// Controller/keyboard input handler for the unified Game Configuration page.
// Direct ←/→ adjustment matches the Quick Menu interaction model.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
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
    final effectiveGyro = gameId == null
        ? (controllerProfiles.global.gyro ?? GyroConfig.off)
        : (controllerProfiles.forApp(gameId).gyro ??
              controllerProfiles.global.gyro ??
              GyroConfig.off);
    final current = switch (item) {
      GameConfigPerfItem(:final field) => effective.valueOf(field),
      GameConfigEnhancementItem(:final option) =>
        effective.enhancements[option.key] ?? option.initial,
      GameConfigControllerTargetItem() =>
        gameId == null
            ? controllerProfiles.global.targetGamepad
            : controllerProfiles.forApp(gameId).targetGamepad,
      GameConfigGyroModeItem() =>
        gameId == null
            ? controllerProfiles.global.gyro?.mode
            : controllerProfiles.forApp(gameId).gyro?.mode,
      GameConfigGyroActivationItem() => effectiveGyro.activation,
      GameConfigGyroSensitivityItem() => effectiveGyro.sensitivityPercent,
      GameConfigGyroInvertYItem() => effectiveGyro.invertY,
      GameConfigPaddleItem(:final paddle) =>
        gameId == null
            ? controllerProfiles.global.paddleMappings[paddle]
            : controllerProfiles.forApp(gameId).paddleMappings[paddle],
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
        final repo = ref.read(controllerProfilesProvider.notifier);
        final target = nextValue as GamepadTarget?;
        run(
          (gameId == null
                  ? repo.setGlobalTarget(target)
                  : repo.setAppTarget(gameId, target))
              .then((_) => _applyControllerLive(gameId)),
        );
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
        final repo = ref.read(controllerProfilesProvider.notifier);
        final mapped = nextValue as String?;
        run(
          (gameId == null
                  ? repo.setGlobalPaddle(paddle, mapped)
                  : repo.setAppPaddle(gameId, paddle, mapped))
              .then((_) => _applyControllerLive(gameId)),
        );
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
        final controllerProfiles = ref.read(controllerProfilesProvider);
        final effectiveGyro = gameId == null
            ? (controllerProfiles.global.gyro ?? GyroConfig.off)
            : (controllerProfiles.forApp(gameId).gyro ??
                  controllerProfiles.global.gyro ??
                  GyroConfig.off);
        sfx(SoundEffect.select);
        _saveGyro(
          gameId,
          effectiveGyro.copyWith(invertY: !effectiveGyro.invertY),
        );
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
        run(repo.clearGameField(gameId, field).then((_) => _applyLive(gameId)));
        say('Reset to global default');
      case GameConfigEnhancementItem(:final option):
        sfx(SoundEffect.select);
        run(
          repo
              .clearGameEnhancement(gameId, option.key)
              .then((_) => _refreshEnhancements(option)),
        );
        say('Reset to global default');
      case GameConfigControllerTargetItem():
        sfx(SoundEffect.select);
        run(
          ref
              .read(controllerProfilesProvider.notifier)
              .setAppTarget(gameId, null)
              .then((_) => _applyControllerLive(gameId)),
        );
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
        run(
          ref
              .read(controllerProfilesProvider.notifier)
              .setAppPaddle(gameId, paddle, null)
              .then((_) => _applyControllerLive(gameId)),
        );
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
        await _applyControllerLive(gameId);
        await _refreshEnhancements();
      }),
    );
    say('Overrides reset to global defaults');
  }

  void _saveGyro(String? gameId, GyroConfig? config) {
    final repo = ref.read(controllerProfilesProvider.notifier);
    run(
      (gameId == null
              ? repo.setGlobalGyro(config)
              : repo.setAppGyro(gameId, config))
          .then((_) => _applyControllerLive(gameId)),
    );
  }

  Future<void> _applyControllerLive(String? gameId) async {
    final applier = ref.read(controllerProfileApplierProvider);
    if (gameId != null && applier.activeAppId == gameId) {
      await applier.apply(gameId);
    } else if (applier.activeAppId == null) {
      await applier.restoreHome();
    }
  }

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

  Future<void> _saveField(
    String? gameId,
    PerfField field,
    Object? value,
  ) async {
    final repo = ref.read(perfProfilesProvider.notifier);
    if (gameId == null) {
      await repo.setGlobalField(field, value);
      return;
    }
    await repo.setGameField(gameId, field, value);
    await _applyLive(gameId);
  }

  Future<void> _saveEnhancement(
    String? gameId,
    EnhancementOption option,
    String value,
  ) async {
    final repo = ref.read(perfProfilesProvider.notifier);
    if (gameId == null) {
      await repo.setGlobalEnhancement(option.key, value);
    } else {
      await repo.setGameEnhancement(gameId, option.key, value);
    }
    await _refreshEnhancements(option);
  }

  Future<void> _applyLive(String gameId) async {
    final running = lifecycle?.snapshot.applicationId;
    if (running != gameId) return;
    final applier = ref.read(perfProfileApplierProvider);
    if (applier.appliedId == gameId) {
      await applier.restore();
    }
    await applier.apply(gameId);
  }

  Future<void> _refreshEnhancements([EnhancementOption? option]) async {
    if (option != null && !option.live) return;
    try {
      await ref.read(enhancementSessionProvider).refresh();
    } on EnhancementException catch (error) {
      this.error(strings.text(error.message));
    }
  }
}
