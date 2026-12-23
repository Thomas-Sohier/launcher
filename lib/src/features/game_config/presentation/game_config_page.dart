// Unified reusable Game Configuration page (Global & Per-game override modes).
// Aligned visually and interactively with the Quick Menu (`launcher_ui` +
// `context.style`).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class GameConfigPage extends ConsumerStatefulWidget {
  const GameConfigPage({super.key});

  @override
  ConsumerState<GameConfigPage> createState() => _GameConfigPageState();
}

class _GameConfigPageState extends ConsumerState<GameConfigPage> {
  final ScrollController _scroll = ScrollController();
  List<GlobalKey> _rowKeys = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(missingEnhancementsProvider.notifier).refresh();
      ref.read(quickSettingsProvider.notifier).load();
      _follow(false);
    });
    ref.listenManual(
      gameConfigNavProvider.select((n) => (n.rowIndex, n.mode)),
      (_, _) =>
          WidgetsBinding.instance.addPostFrameCallback((_) => _follow(true)),
    );
  }

  void _follow(bool animate) {
    if (!mounted || !_scroll.hasClients) return;
    final nav = ref.read(gameConfigNavProvider);
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    if (nav.rowIndex == 0) {
      _scroll.scrollTo(0, motion: motion);
      return;
    }
    final target = _rowKeys.elementAtOrNull(nav.rowIndex)?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .35,
      duration: motion.medium,
      curve: motion.standard,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = ref.watch(gameConfigNavProvider);
    final items = ref.watch(gameConfigItemsProvider);
    final profiles =
        ref.watch(perfProfilesProvider).value ?? PerfProfiles.empty;
    final controllerProfiles = ref.watch(controllerProfilesProvider);
    final defaultTarget = ref.watch(
      settingsProvider.select((s) => s.targetGamepad),
    );
    final topology = ref.watch(cpuTopologyProvider).value;
    final physicalCores = topology?.physicalCoreCount ?? 0;
    final hardware = ref.watch(quickSettingsProvider);
    final missing = ref.watch(missingEnhancementsProvider);
    final pins = ref.watch(settingsProvider.select((s) => s.quickPins));
    final strings = context.launcher.strings;

    if (_rowKeys.length != items.length) {
      _rowKeys = List.generate(items.length, (_) => GlobalKey());
    }

    final game = nav.mode.game;
    final gameOverride = game == null ? null : profiles.apps[game.id];
    final controllerOverride = game == null
        ? null
        : controllerProfiles.apps[game.id];
    final hasOverrides =
        (gameOverride != null &&
            gameOverride.enabled &&
            (!gameOverride.isEmpty || gameOverride.enhancements.isNotEmpty)) ||
        (controllerOverride != null && !controllerOverride.isEmpty);
    final effectiveProfile = game == null
        ? profiles.activeGlobal
        : profiles.resolveConfigForGame(game.id);
    final effectiveEnhancements = EnhancementValues(
      effectiveProfile.enhancements,
    );
    final obstacles = game == null
        ? const <String, String>{}
        : (ref
                  .watch(gameConfigObstaclesProvider(game))
                  .unwrapPrevious()
                  .value ??
              const <String, String>{});

    final title = game == null
        ? strings.text('Game configuration')
        : strings.labelled('Profile', game.title);

    final selectedItem = items.elementAtOrNull(nav.rowIndex);
    final selectedOverridden = _isOverridden(
      selectedItem,
      gameOverride,
      controllerOverride,
    );
    final selectedCanPin =
        game == null &&
        selectedItem is GameConfigEnhancementItem &&
        !selectedItem.option.isMissing(missing);
    final selectedPinned =
        selectedItem is GameConfigEnhancementItem &&
        pins.contains(selectedItem.option.key);
    final selectedHasHelp = _hasHelp(selectedItem);

    return LauncherStyleScope.settings(
      child: Builder(
        builder: (context) {
          final style = context.style;
          return ColoredBox(
            color: style.colors.background,
            child: SafeArea(
              child: Column(
                children: [
                  PageHeaderBar(icon: Icons.tune_rounded, title: title),
                  Expanded(
                    child: Scrollbar(
                      controller: _scroll,
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: style.settings.contentPadding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (game != null) ...[
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: style.settings.valuePartGap,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        hasOverrides
                                            ? strings.text(
                                                'Custom overrides active for this game',
                                              )
                                            : strings.text(
                                                'Inheriting all global defaults',
                                              ),
                                        style: style.text.bodyMuted,
                                      ),
                                    ),
                                    StatusChip(
                                      label: strings.text(
                                        hasOverrides ? 'Modified' : 'Global',
                                      ),
                                      muted: !hasOverrides,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            for (var i = 0; i < items.length; i++) ...[
                              if (items[i].section case final section?)
                                SectionHeading(label: strings.text(section)),
                              KeyedSubtree(
                                key: _rowKeys[i],
                                child: Touchable(
                                  target: TouchItem(TouchArea.settingsRow, i),
                                  child: _GameConfigRow(
                                    item: items[i],
                                    selected: nav.rowIndex == i,
                                    isGlobal: game == null,
                                    effectiveProfile: effectiveProfile,
                                    effectiveEnhancements:
                                        effectiveEnhancements,
                                    gameOverride: gameOverride,
                                    controllerProfile: game == null
                                        ? controllerProfiles.global
                                        : controllerProfiles.forApp(game.id),
                                    defaultTarget: defaultTarget,
                                    hasOverrides: hasOverrides,
                                    physicalCores: physicalCores,
                                    hardware: hardware,
                                    missing: missing,
                                    obstacles: obstacles,
                                    pinned:
                                        items[i] is GameConfigEnhancementItem &&
                                        pins.contains(
                                          (items[i]
                                                  as GameConfigEnhancementItem)
                                              .option
                                              .key,
                                        ),
                                    showRule:
                                        i + 1 < items.length &&
                                        items[i + 1].section == null,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  _GameConfigHintBar(
                    isGlobal: game == null,
                    canResetRow: game != null && selectedOverridden,
                    canResetAll: game != null && hasOverrides,
                    canPin: selectedCanPin,
                    isPinned: selectedPinned,
                    hasHelp: selectedHasHelp,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static bool _isOverridden(
    GameConfigItem? item,
    GamePerfProfile? override,
    ControllerProfile? controllerOverride,
  ) {
    if (item == null) return false;
    return switch (item) {
      GameConfigPerfItem(:final field) =>
        override != null && override.enabled && override.valueOf(field) != null,
      GameConfigEnhancementItem(:final option) =>
        override != null &&
            override.enabled &&
            override.enhancements.containsKey(option.key),
      GameConfigControllerTargetItem() =>
        controllerOverride?.targetGamepad != null,
      GameConfigPaddleItem(:final paddle) =>
        controllerOverride?.paddleMappings.containsKey(paddle) ?? false,
      GameConfigEnhancementStatusItem() || GameConfigResetAllItem() => false,
    };
  }

  static bool _hasHelp(GameConfigItem? item) => switch (item) {
    GameConfigPerfItem(:final field) => perfFieldHelp(field) != null,
    GameConfigEnhancementItem() || GameConfigEnhancementStatusItem() => true,
    _ => false,
  };
}

class _GameConfigRow extends StatelessWidget {
  const _GameConfigRow({
    required this.item,
    required this.selected,
    required this.isGlobal,
    required this.effectiveProfile,
    required this.effectiveEnhancements,
    required this.gameOverride,
    required this.controllerProfile,
    required this.defaultTarget,
    required this.hasOverrides,
    required this.physicalCores,
    required this.hardware,
    required this.missing,
    required this.obstacles,
    required this.pinned,
    required this.showRule,
  });

  final GameConfigItem item;
  final bool selected;
  final bool isGlobal;
  final GamePerfProfile effectiveProfile;
  final EnhancementValues effectiveEnhancements;
  final GamePerfProfile? gameOverride;
  final ControllerProfile controllerProfile;
  final GamepadTarget defaultTarget;
  final bool hasOverrides;
  final int physicalCores;
  final QuickSettings hardware;
  final EnhancementGaps missing;
  final Map<String, String> obstacles;
  final bool pinned;
  final bool showRule;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final item = this.item;

    if (item is GameConfigEnhancementStatusItem) {
      return SettingRow(
        leadingIcon: Icons.info_outline_rounded,
        label: item.system.name,
        description: selected ? strings.text(item.system.requirement) : null,
        selected: selected,
        showRule: showRule,
        badge: StatusChip(label: strings.text(item.status.label), muted: true),
        value: SettingValue(
          text: strings.text('Details'),
          selected: selected,
          readOnly: true,
        ),
      );
    }

    if (item is GameConfigResetAllItem) {
      return SettingRow(
        leadingIcon: Icons.restart_alt_rounded,
        label: strings.text(item.label),
        description: selected && item.description != null
            ? strings.text(item.description!)
            : null,
        selected: selected,
        enabled: hasOverrides,
        showRule: false,
        value: SettingValue(
          text: strings.text('Reset'),
          selected: selected,
          readOnly: !hasOverrides,
        ),
      );
    }

    final enabled = isGameConfigItemEnabled(
      item: item,
      effectiveProfile: effectiveProfile,
      effectiveEnhancements: effectiveEnhancements,
      missing: missing,
      obstacles: obstacles,
      hasOverrides: hasOverrides,
    );

    final (
      icon,
      overridden,
      displayText,
      isToggle,
      toggleOn,
      level,
      detail,
    ) = switch (item) {
      GameConfigPerfItem(:final field) => _perfRowData(field, strings),
      GameConfigEnhancementItem(:final option) => _enhancementRowData(
        option,
        strings,
      ),
      GameConfigControllerTargetItem() => _controllerTargetRowData(strings),
      GameConfigPaddleItem(:final paddle) => _paddleRowData(paddle, strings),
      _ => (null, false, '', false, false, null, null),
    };

    final badge = _buildBadge(strings, overridden: overridden, pinned: pinned);

    if (item is GameConfigPerfItem &&
        item.field == PerfField.performanceProfile) {
      final modeItems = hardware.profiles.isNotEmpty
          ? hardware.profiles
          : const ['low-power', 'balanced', 'performance', 'custom'];
      return SettingRow(
        leadingIcon: icon,
        label: strings.text(item.label),
        description:
            detail ??
            (selected && item.description != null
                ? strings.text(item.description!)
                : null),
        badge: badge,
        selected: selected,
        enabled: enabled,
        showRule: showRule,
        flexibleValue: true,
        value: SegmentedChoice<String>(
          items: modeItems,
          selected: effectiveProfile.performanceProfile,
          labelBuilder: (id) => quickModeLabel(strings, id),
          targetBuilder: (id) =>
              TouchItem(TouchArea.choice, GameConfigSegmentTarget(id)),
        ),
      );
    }

    final description =
        detail ??
        (selected && item.description != null
            ? strings.text(item.description!)
            : null);

    final Widget valueWidget;
    if (isToggle) {
      valueWidget = ToggleSwitch(on: toggleOn);
    } else {
      valueWidget = SettingValue(
        text: displayText,
        level: level,
        chevrons: enabled,
        selected: selected && enabled,
        readOnly: !enabled,
      );
    }

    return SettingRow(
      leadingIcon: icon,
      label: strings.text(item.label),
      description: description,
      badge: badge,
      selected: selected,
      enabled: enabled,
      showRule: showRule,
      value: valueWidget,
    );
  }

  Widget? _buildBadge(
    AppStrings strings, {
    required bool overridden,
    required bool pinned,
  }) {
    if (!isGlobal) {
      return StatusChip(
        label: strings.text(overridden ? 'Modified' : 'Global'),
        muted: !overridden,
      );
    }
    if (pinned) {
      return StatusChip(label: strings.text('Quick menu'));
    }
    return null;
  }

  (IconData?, bool, String, bool, bool, double?, String?) _perfRowData(
    PerfField field,
    AppStrings strings,
  ) {
    final overrideVal = (gameOverride != null && gameOverride!.enabled)
        ? gameOverride!.valueOf(field)
        : null;
    final overridden = overrideVal != null;
    final effectiveVal = effectiveProfile.valueOf(field);
    final text = formatPerfFieldValue(field, effectiveVal, strings);
    final isToggle =
        (field == PerfField.cpuBoost ||
            field == PerfField.smtEnabled ||
            field == PerfField.allowTearing) &&
        effectiveVal is bool;

    double? level;
    switch (field) {
      case PerfField.tdpWatts:
        if (effectiveVal is int) {
          final min = hardware.tdp?.min ?? 5;
          final max = hardware.tdp?.max ?? 40;
          level = max == min
              ? 0
              : ((effectiveVal - min) / (max - min)).clamp(0, 1);
        }
      case PerfField.gpuClockMhz:
        if (effectiveVal is int) {
          final min = hardware.gpuClock?.min ?? 800;
          final max = hardware.gpuClock?.effectiveMax ?? 2700;
          level = max == min
              ? 0
              : ((effectiveVal - min) / (max - min)).clamp(0, 1);
        }
      case PerfField.sharpness:
        if (effectiveVal is int) {
          level = (effectiveVal / DisplayPerfPort.maxSharpness).clamp(0, 1);
        }
      default:
        break;
    }

    return (
      perfFieldIcon(field),
      overridden,
      text,
      isToggle,
      effectiveVal == true,
      level,
      null,
    );
  }

  (IconData?, bool, String, bool, bool, double?, String?) _enhancementRowData(
    EnhancementOption option,
    AppStrings strings,
  ) {
    final overrideMap = (gameOverride != null && gameOverride!.enabled)
        ? gameOverride!.enhancements
        : const <String, String>{};
    final overridden = overrideMap.containsKey(option.key);
    final effectiveVal = effectiveEnhancements[option];
    final text = formatEnhancementValue(option, effectiveVal, strings);
    final obstacle = obstacles[option.key];
    final missingReason = option.isMissing(missing) ? option.requirement : null;
    final detail = obstacle != null
        ? strings.text(obstacle)
        : missingReason != null
        ? strings.text(missingReason)
        : null;
    return (
      option.icon,
      overridden,
      text,
      option.isToggle && missingReason == null && obstacle == null,
      effectiveVal == 'on',
      null,
      detail,
    );
  }

  (IconData?, bool, String, bool, bool, double?, String?)
  _controllerTargetRowData(AppStrings strings) {
    final target = controllerProfile.targetGamepad;
    final label = switch (target) {
      null =>
        isGlobal
            ? switch (defaultTarget) {
                GamepadTarget.xb360 => 'Xbox 360',
                GamepadTarget.ds5 => 'DualSense',
              }
            : strings.text('Global'),
      GamepadTarget.xb360 => 'Xbox 360',
      GamepadTarget.ds5 => 'DualSense',
    };
    return (
      Icons.sports_esports_rounded,
      !isGlobal && target != null,
      label,
      false,
      false,
      null,
      null,
    );
  }

  (IconData?, bool, String, bool, bool, double?, String?) _paddleRowData(
    String paddle,
    AppStrings strings,
  ) {
    final mapped = controllerProfile.paddleMappings[paddle];
    return (
      Icons.gamepad_rounded,
      !isGlobal && mapped != null,
      mapped ?? strings.text(isGlobal ? 'None' : 'Global'),
      false,
      false,
      null,
      null,
    );
  }
}

class _GameConfigHintBar extends StatelessWidget {
  const _GameConfigHintBar({
    required this.isGlobal,
    required this.canResetRow,
    required this.canResetAll,
    required this.canPin,
    required this.isPinned,
    required this.hasHelp,
  });

  final bool isGlobal;
  final bool canResetRow;
  final bool canResetAll;
  final bool canPin;
  final bool isPinned;
  final bool hasHelp;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final gap = SizedBox(width: context.style.settings.footerHintGap);
    return ControllerHintBar(
      children: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        gap,
        ControllerHint(
          button: ControllerButtonGlyph.leftRight,
          label: strings.text('Adjust'),
        ),
        if (hasHelp) ...[
          gap,
          ControllerHint(button: '+', label: strings.text('Help')),
        ],
        if (isGlobal && canPin) ...[
          gap,
          ControllerHint(
            button: 'Y',
            label: strings.text(
              isPinned ? 'Remove from quick menu' : 'Add to quick menu',
            ),
          ),
        ],
        if (!isGlobal && canResetRow) ...[
          gap,
          ControllerHint(button: 'Y', label: strings.text('Reset')),
        ],
        if (!isGlobal && canResetAll) ...[
          gap,
          ControllerHint(button: 'X', label: strings.text('Reset all')),
        ],
      ],
    );
  }
}
