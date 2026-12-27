// One row of the game configuration, whatever it sets: the line that says
// where its value comes from, then the control.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Hands [target] to the shell, which owns every action.
void touchGameConfig(BuildContext context, GameConfigTouch target) =>
    TouchInput.maybeOf(context)?.call(TouchItem(TouchArea.choice, target));

/// Most values a segmented control stays readable with; past it, a stepper.
const _maxSegments = 9;

class GameConfigRowView extends ConsumerWidget {
  const GameConfigRowView({
    super.key,
    required this.item,
    required this.focused,
  });

  final GameConfigItem item;
  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final strings = context.launcher.strings;
    final row = ref.watch(
      gameConfigValuesProvider.select((values) => values.rowOf(item)),
    );
    final isGlobal = ref.watch(
      gameConfigNavProvider.select((n) => n.mode.isGlobal),
    );
    final meta = _hasOrigin(item)
        ? isGlobal
              ? row.pinnable
                    ? _PinLine(id: item.id, pinned: row.pinned)
                    : null
              : row.overridden || !_refines(item)
              ? _OriginLine(id: item.id, row: row)
              : null
        : null;
    final item_ = item;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (meta != null) ...[meta, SizedBox(height: style.gameConfig.metaGap)],
        FocusFrame(
          active: focused,
          outline: false,
          child: _GameConfigControl(item: item, row: row, focused: focused),
        ),
        // The mock-up words it under the card, not in it.
        if (item_ is GameConfigControllerTargetItem) ...[
          SizedBox(height: style.gameConfig.rowGap),
          Padding(
            padding: style.gameConfig.metaPadding,
            child: Text(
              strings.text(item_.description!),
              style: style.gameConfig.metaInherited,
            ),
          ),
        ],
      ],
    );
  }

  /// Rows that only refine another one, or a paddle left alone: they speak up
  /// when the game changes them.
  static bool _refines(GameConfigItem item) => switch (item) {
    GameConfigEnhancementItem(:final option) => option == makoOutput,
    GameConfigGyroActivationItem() ||
    GameConfigGyroSensitivityItem() ||
    GameConfigGyroInvertYItem() ||
    GameConfigPaddleItem() => true,
    _ => false,
  };

  /// Rows that say where their value comes from: not the ones that only refine
  /// the row above, nor what no game can change.
  static bool _hasOrigin(GameConfigItem item) => switch (item) {
    GameConfigPerfItem(field: PerfField.gpuClockMhz) ||
    GameConfigHdrItem() ||
    GameConfigUnavailableItem() ||
    GameConfigEnhancementStatusItem() ||
    GameConfigOverrideItem() ||
    GameConfigResetAllItem() => false,
    _ => true,
  };
}

/// "Modified for this game · Global: 15 W — Restore", or "Inherited".
class _OriginLine extends StatelessWidget {
  const _OriginLine({required this.id, required this.row});

  final String id;
  final GameConfigRow row;

  @override
  Widget build(BuildContext context) {
    final style = context.style.gameConfig;
    final strings = context.launcher.strings;
    if (!row.overridden) {
      return Padding(
        padding: style.metaPadding,
        child: Text(
          strings.text('Inherited from global profile'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.metaInherited,
        ),
      );
    }
    return Padding(
      padding: style.metaPadding,
      child: Row(
        children: [
          Text(
            strings.text('Modified for this game'),
            style: style.metaModified,
          ),
          SizedBox(width: style.pipelineGap),
          Expanded(
            child: Text(
              '· ${strings.globalValue(row.globalText)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.metaGlobal,
            ),
          ),
          _MetaAction(
            icon: LucideIcons.rotateCcw,
            label: strings.text('Restore'),
            onTap: () => touchGameConfig(context, TouchReset(id)),
          ),
        ],
      ),
    );
  }
}

/// "Global default value — Pin", on what the quick menu can hold.
class _PinLine extends StatelessWidget {
  const _PinLine({required this.id, required this.pinned});

  final String id;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final style = context.style.gameConfig;
    final strings = context.launcher.strings;
    return Padding(
      padding: style.metaPadding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              strings.text('Global default value'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.metaInherited,
            ),
          ),
          _MetaAction(
            icon: LucideIcons.pin,
            active: pinned,
            label: strings.text(pinned ? 'Pinned to the quick menu' : 'Pin'),
            onTap: () => touchGameConfig(context, TouchPin(id)),
          ),
        ],
      ),
    );
  }
}

class _MetaAction extends StatelessWidget {
  const _MetaAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final style = context.style.gameConfig;
    final text = style.metaAction(active: active);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: style.metaIconSize, color: text.color),
          SizedBox(width: style.metaIconGap),
          Text(label, style: text),
        ],
      ),
    );
  }
}

class _GameConfigControl extends StatelessWidget {
  const _GameConfigControl({
    required this.item,
    required this.row,
    required this.focused,
  });

  final GameConfigItem item;
  final GameConfigRow row;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final item = this.item;
    final id = item.id;
    final label = strings.text(item.label);
    final description = switch (item.description) {
      final text? => strings.text(text),
      null => null,
    };
    void touch(GameConfigTouch target) => touchGameConfig(context, target);
    void select() => touch(TouchRow(id));

    switch (item) {
      case GameConfigEnhancementStatusItem():
        return ConsoleActionRow(
          label: item.system.name,
          trailingText: row.text,
          focused: focused,
          onTap: select,
        );
      case GameConfigResetAllItem() || GameConfigOverrideItem():
        // Drawn by the summary.
        return const SizedBox.shrink();
      case GameConfigUnavailableItem():
        return ConsoleActionRow(
          label: label,
          focused: focused,
          disabledReason: row.disabledReason,
        );
      case _ when item.isToggle:
        return ConsoleToggleRow(
          label: label,
          description: description,
          checked: row.isOn,
          focused: focused,
          disabledReason: row.disabledReason,
          onTap: select,
        );
      case _ when item.isSlider:
        final numbers = [for (final choice in row.choices) ?(choice as int?)];
        if (numbers.length < 2) break;
        final min = numbers.first.toDouble();
        return ConsoleSliderCard(
          label: label,
          displayValue: row.text,
          value: (row.value as int?)?.toDouble() ?? min,
          min: min,
          max: numbers.last.toDouble(),
          focused: focused,
          disabledReason: row.disabledReason,
          onTap: select,
          onChanged: (value) => touch(TouchValue(id, _nearest(numbers, value))),
        );
      case _
          when _segmented(item) &&
              row.choices.length > 1 &&
              row.choices.length <= _maxSegments:
        return ConsoleSegmentedControl<Object?>(
          label: label,
          value: row.value,
          options: [
            for (final (index, choice) in row.choices.indexed)
              ConsoleSegmentedOption(value: choice, label: row.labels[index]),
          ],
          focused: focused,
          disabledReason: row.disabledReason,
          onTap: select,
          onChanged: (value) => touch(TouchValue(id, value)),
        );
      default:
        break;
    }
    return ConsoleStepperRow(
      label: label,
      description: description,
      valueText: row.text,
      focused: focused,
      disabledReason: row.disabledReason,
      onTap: select,
      onPrev: () => touch(TouchStep(id, -1)),
      onNext: () => touch(TouchStep(id, 1)),
    );
  }

  static bool _segmented(GameConfigItem item) => switch (item) {
    GameConfigPerfItem(:final field) => switch (field) {
      PerfField.performanceProfile ||
      PerfField.scalingFilter ||
      PerfField.scalingMode ||
      PerfField.vrs ||
      PerfField.perfOverlayLevel => true,
      _ => false,
    },
    GameConfigEnhancementItem() ||
    GameConfigControllerTargetItem() ||
    GameConfigGyroModeItem() ||
    GameConfigGyroActivationItem() => true,
    _ => false,
  };

  static int _nearest(List<int> choices, double value) =>
      choices.reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);
}
