// One line of the quick menu rendered with the shared Phase 1 console
// controls: ConsoleSliderCard, ConsoleSegmentedControl, ConsoleStepperRow,
// ConsoleToggleRow, ConsoleWireGuardRow, and ConsoleCard.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickRowItem extends ConsumerWidget {
  const QuickRowItem({
    super.key,
    required this.row,
    required this.open,
    required this.layout,
    this.hideNextLaunchNote = false,
  });

  final QuickItem row;

  /// Section expanded (Advanced or Graphics experts).
  final bool open;

  /// What decides where the row sits, for [QuickReveal].
  final Object layout;

  /// Inside a graphics engine accordion whose header already states whether
  /// changes apply live or on next launch, avoid repeating the same note on
  /// every row (blockers/obstacles still show).
  final bool hideNextLaunchNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final view = ref.watch(quickRowViewProvider((row, strings)));
    final volumeMuted =
        row == QuickRow.volume &&
        ref.watch(quickSettingsProvider.select((s) => s.volumeMuted));
    final blocked = view.blocked;
    final fraction = view.fraction;
    final toggle = view.toggle;
    final detail = hideNextLaunchNote && !blocked ? null : view.detail;
    final labelText = strings.text(quickLabel(row));
    final iconData = volumeMuted ? Icons.volume_off_rounded : quickIcon(row);
    final onTouch = TouchInput.maybeOf(context);

    VoidCallback? selectOrStep(NavKey key) {
      if (onTouch == null) return null;
      return () {
        if (!highlighted) {
          onTouch(TouchItem(TouchArea.choice, row));
          return;
        }
        onTouch(TouchKey(key));
      };
    }

    VoidCallback? tapToggle() {
      if (onTouch == null) return null;
      return () {
        if (!highlighted) {
          onTouch(TouchItem(TouchArea.choice, row));
          return;
        }
        onTouch(const TouchKey(NavKey.a));
      };
    }

    Widget buildBody() {
      // 1. WireGuard full-width row (uses dynamic accentSoft/accentBorder).
      if (row == QuickRow.wireGuard) {
        final airplane =
            ref.watch(connectivityProvider.select((r) => r.airplane)) ?? false;
        final wg = ref.watch(wireGuardProvider);
        final activeTunnel = wg.tunnels.where((t) => t.isUp).firstOrNull;
        final isActive = !airplane && activeTunnel != null;
        final displayTunnel = activeTunnel ?? wg.tunnels.firstOrNull;
        final tunnelName = displayTunnel?.name ?? strings.text('Off');
        final statusLabel = airplane
            ? strings.text('Cut')
            : isActive
            ? strings.text('Active')
            : strings.text('Inactive');
        final subtitle = switch (displayTunnel) {
          final t? when isActive => t.name,
          final t? => t.name,
          null => strings.text('Turned off'),
        };
        return ConsoleWireGuardRow(
          icon: isActive ? Icons.verified_user_rounded : quickIcon(row),
          title: labelText,
          statusLabel: statusLabel,
          subtitle: subtitle,
          tunnelLabel: tunnelName,
          active: isActive,
          disabled: airplane,
          focused: highlighted,
          onTap: tapToggle(),
          onPrev: selectOrStep(NavKey.left),
          onNext: selectOrStep(NavKey.right),
        );
      }

      // 2. Two-line slider card (brightness, volume, TDP, GPU clock, etc.).
      if (fraction != null) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConsoleSliderCard(
              icon: iconData,
              label: labelText,
              value: fraction,
              max: 1,
              displayValue: view.text,
              focused: highlighted,
              onTap: onTouch == null
                  ? null
                  : () => onTouch(TouchItem(TouchArea.choice, row)),
              onChanged: onTouch == null || blocked
                  ? null
                  : (next) {
                      if (!highlighted) {
                        onTouch(TouchItem(TouchArea.choice, row));
                      }
                      final delta = next - fraction;
                      if (delta.abs() < 0.01) return;
                      onTouch(TouchKey(delta < 0 ? NavKey.left : NavKey.right));
                    },
            ),
            if (detail != null) ...[
              SizedBox(height: modal.quickBarDetailGap),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: style.surfaces.consoleSmallGap,
                ),
                child: Text(detail, style: style.text.itemDetail),
              ),
            ],
          ],
        );
      }

      // 3. Binary toggle switch row (CPU Boost, SMT, binary QuickPin).
      if (toggle != null) {
        return Semantics(
          toggled: toggle,
          child: ConsoleToggleRow(
            label: labelText,
            checked: toggle,
            description: detail,
            focused: highlighted,
            onTap: tapToggle(),
          ),
        );
      }

      // 4. Performance mode segmented control (Éco | Équilibré | Perf | Perso).
      if (row == QuickRow.performance) {
        return _PerformanceSegments(
          focused: highlighted,
          description: detail,
          onTap: onTouch == null
              ? null
              : () => onTouch(TouchItem(TouchArea.choice, row)),
        );
      }

      // 5. Scaling filter segmented control (Linéaire | Net | Entier | FSR).
      if (row == QuickRow.scalingFilter) {
        return _ScalingFilterSegments(
          focused: highlighted,
          onTap: onTouch == null
              ? null
              : () => onTouch(TouchItem(TouchArea.choice, row)),
          onTouch: onTouch,
        );
      }

      // 6. Overlay / MangoHud stats segmented control.
      if (row == QuickRow.overlay) {
        return _OverlaySegments(
          focused: highlighted,
          onTap: onTouch == null
              ? null
              : () => onTouch(TouchItem(TouchArea.choice, row)),
          onTouch: onTouch,
        );
      }

      // 7. Graphics enhancement choice pins with 2..5 choices render as
      //    ConsoleSegmentedControl for iso-mockup parity with screenshot 06.
      if (row case QuickPin(:final option)) {
        if (option.choices.length >= 2 && option.choices.length <= 5) {
          return _PinSegments(
            option: option,
            label: labelText,
            valueLabel: view.text,
            focused: highlighted,
            onTap: onTouch == null
                ? null
                : () => onTouch(TouchItem(TouchArea.choice, row)),
            onTouch: onTouch,
          );
        }
      }

      // 8. Expandable section header (Advanced / Graphics experts).
      if (row == QuickRow.advanced || row is QuickSectionToggle) {
        return ConsoleCard(
          focused: highlighted,
          onTap: onTouch == null
              ? null
              : () => onTouch(TouchItem(TouchArea.choice, row)),
          child: Row(
            children: [
              Icon(
                quickIcon(row),
                size: style.surfaces.consoleIconSize,
                color: highlighted ? style.colors.accent : style.colors.muted,
              ),
              SizedBox(width: style.surfaces.consoleInlineGap),
              Expanded(
                child: Text(
                  labelText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
              ),
              Icon(
                open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
                size: style.surfaces.consoleChevronSize,
                color: highlighted ? style.colors.accent : style.colors.muted,
              ),
            ],
          ),
        );
      }

      // 9. Stepper row (audioOutput, fpsLimit, cpuCores, epp, gyroMode, etc.).
      return ConsoleStepperRow(
        label: labelText,
        valueText: view.text,
        description: detail,
        focused: highlighted,
        onTap: onTouch == null
            ? null
            : () => onTouch(TouchItem(TouchArea.choice, row)),
        onPrev: selectOrStep(NavKey.left),
        onNext: selectOrStep(NavKey.right),
      );
    }

    final item = Padding(
      padding: EdgeInsets.only(bottom: style.surfaces.consoleRowGap),
      child: buildBody(),
    );

    return QuickReveal(active: highlighted, layout: (row, layout), child: item);
  }
}

/// Performance modes (`Éco | Équilibré | Perf | Perso`) as a solid-accent
/// segmented control.
class _PerformanceSegments extends ConsumerWidget {
  const _PerformanceSegments({
    required this.focused,
    this.description,
    this.onTap,
  });

  final bool focused;
  final String? description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:profiles, :current) = ref.watch(
      quickSettingsProvider.select(
        (s) => (profiles: ValueList(s.profiles), current: s.profile),
      ),
    );
    final strings = context.launcher.strings;
    final onTouch = TouchInput.maybeOf(context);
    final options = [
      for (final id in profiles)
        ConsoleSegmentedOption<String>(
          value: id,
          label: quickModeLabel(strings, id),
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSegmentedControl<String>(
          options: options,
          value: current ?? (profiles.isNotEmpty ? profiles.first : ''),
          focused: focused,
          onTap: onTap,
          onChanged: onTouch == null
              ? null
              : (id) => onTouch(TouchItem(TouchArea.choice, QuickSegment(id))),
        ),
        if (description != null) ...[
          SizedBox(height: context.style.modal.quickBarDetailGap),
          Text(description!, style: context.style.text.itemDetail),
        ],
      ],
    );
  }
}

/// Gamescope image filter segmented control using the dynamic accent.
class _ScalingFilterSegments extends ConsumerWidget {
  const _ScalingFilterSegments({
    required this.focused,
    this.onTap,
    this.onTouch,
  });

  final bool focused;
  final VoidCallback? onTap;
  final ValueChanged<TouchTarget>? onTouch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      perfMenuProvider.select((p) => p.display.scalingFilter),
    );
    final strings = context.launcher.strings;
    const filters = [
      ScalingFilter.linear,
      ScalingFilter.nearest,
      ScalingFilter.fsr,
      ScalingFilter.nis,
    ];
    final options = [
      for (final f in filters)
        ConsoleSegmentedOption<ScalingFilter>(
          value: f,
          label: strings.text(quickFilterLabels[f] ?? f.name),
        ),
    ];
    final selected = current ?? ScalingFilter.linear;
    return ConsoleSegmentedControl<ScalingFilter>(
      label: strings.text(quickRowLabels[QuickRow.scalingFilter]!),
      options: options,
      value: selected,
      focused: focused,
      onTap: onTap,
      onChanged: onTouch == null
          ? null
          : (target) {
              if (!focused) {
                onTouch!(
                  const TouchItem(TouchArea.choice, QuickRow.scalingFilter),
                );
              }
              final from = filters.indexOf(selected);
              final to = filters.indexOf(target);
              if (from < 0 || to < 0 || from == to) return;
              final key = to > from ? NavKey.right : NavKey.left;
              for (var i = 0; i < (to - from).abs(); i++) {
                onTouch!(TouchKey(key));
              }
            },
    );
  }
}

/// MangoHud overlay level segmented control using the dynamic accent.
class _OverlaySegments extends ConsumerWidget {
  const _OverlaySegments({required this.focused, this.onTap, this.onTouch});

  final bool focused;
  final VoidCallback? onTap;
  final ValueChanged<TouchTarget>? onTouch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(perfMenuProvider.select((p) => p.overlay));
    final strings = context.launcher.strings;
    const levels = PerfOverlayLevel.values;
    final options = [
      for (final level in levels)
        ConsoleSegmentedOption<PerfOverlayLevel>(
          value: level,
          label: strings.text(quickStatsLabels[level] ?? level.name),
        ),
    ];
    final selected = current ?? PerfOverlayLevel.off;
    return ConsoleSegmentedControl<PerfOverlayLevel>(
      label: strings.text(quickRowLabels[QuickRow.overlay]!),
      options: options,
      value: selected,
      focused: focused,
      onTap: onTap,
      onChanged: onTouch == null
          ? null
          : (target) {
              if (!focused) {
                onTouch!(const TouchItem(TouchArea.choice, QuickRow.overlay));
              }
              final from = levels.indexOf(selected);
              final to = levels.indexOf(target);
              if (from < 0 || to < 0 || from == to) return;
              final key = to > from ? NavKey.right : NavKey.left;
              for (var i = 0; i < (to - from).abs(); i++) {
                onTouch!(TouchKey(key));
              }
            },
    );
  }
}

/// Enhancement option segmented control (e.g. OptiScaler Upscaler / Ratio,
/// MAKO Frame Gen multiplier).
class _PinSegments extends ConsumerWidget {
  const _PinSegments({
    required this.option,
    required this.label,
    required this.valueLabel,
    required this.focused,
    this.onTap,
    this.onTouch,
  });

  final EnhancementOption option;
  final String label;
  final String valueLabel;
  final bool focused;
  final VoidCallback? onTap;
  final ValueChanged<TouchTarget>? onTouch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      quickEnhancementsProvider.select((v) => v[option]),
    );
    final strings = context.launcher.strings;
    final choices = option.choices;
    final options = [
      for (final c in choices)
        ConsoleSegmentedOption<String>(
          value: c.id,
          label: strings.text(c.label),
        ),
    ];
    return ConsoleSegmentedControl<String>(
      label: label,
      valueLabel: valueLabel,
      options: options,
      value: current,
      focused: focused,
      onTap: onTap,
      onChanged: onTouch == null
          ? null
          : (target) {
              if (!focused) {
                onTouch!(TouchItem(TouchArea.choice, QuickPin(option)));
              }
              final from = choices.indexWhere((c) => c.id == current);
              final to = choices.indexWhere((c) => c.id == target);
              if (from < 0 || to < 0 || from == to) return;
              final key = to > from ? NavKey.right : NavKey.left;
              for (var i = 0; i < (to - from).abs(); i++) {
                onTouch!(TouchKey(key));
              }
            },
    );
  }
}
