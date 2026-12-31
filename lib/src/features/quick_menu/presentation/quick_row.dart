// One line of the quick menu, drawn with the shared console controls. A row the
// machine cannot drive stays there, dimmed, with the reason.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/audio/models/audio_route_label.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_wireguard_row.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Sends what a finger did on a row; null when touch is off.
ValueChanged<QuickTouch>? quickTouchOf(BuildContext context) {
  final send = TouchInput.maybeOf(context);
  return send == null
      ? null
      : (touch) => send(TouchItem(TouchArea.choice, touch));
}

class QuickRowItem extends ConsumerWidget {
  const QuickRowItem({
    super.key,
    required this.row,
    this.open = false,
    required this.layout,
    this.first = false,
    this.hideNextLaunchNote = false,
  });

  final QuickItem row;

  /// Fold expanded (more settings, graphics experts).
  final bool open;

  /// What decides where the row sits, for [QuickReveal].
  final Object layout;
  final bool first;

  /// Inside a graphics engine, whose header already says when changes apply.
  final bool hideNextLaunchNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focused = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final strings = context.launcher.strings;
    final view = ref.watch(quickRowViewProvider((row, strings)));
    final detail = hideNextLaunchNote ? null : view.detail;
    final style = context.style;
    final control = _control(context, ref, view, detail, focused: focused);
    // The switches and the steppers show the detail themselves.
    final below = detail != null && (view.fraction != null || _isSegmented)
        ? detail
        : null;
    return QuickReveal(
      active: focused,
      first: first,
      layout: (row, layout),
      child: Touchable(
        target: TouchItem(TouchArea.choice, row),
        child: below == null
            ? control
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  control,
                  SizedBox(height: style.surfaces.consoleSmallGap),
                  Text(below, style: style.text.consoleRowDescription),
                ],
              ),
      ),
    );
  }

  bool get _isSegmented => switch (row) {
    QuickRow.scope ||
    QuickRow.performance ||
    QuickRow.scalingFilter ||
    QuickRow.overlay => true,
    QuickPin(:final option) => _segmentedPin(option),
    _ => false,
  };

  /// A long list keeps its chevrons: its segments could not be read.
  static bool _segmentedPin(EnhancementOption option) =>
      !isQuickToggleOption(option) && option.choices.length <= 7;

  Widget _control(
    BuildContext context,
    WidgetRef ref,
    QuickRowView view,
    String? detail, {
    required bool focused,
  }) {
    final strings = context.launcher.strings;
    final label = strings.text(quickLabel(row));
    final touch = quickTouchOf(context);
    final reason = view.reason;
    if (row == QuickRow.wireGuard) return QuickWireGuardRow(focused: focused);
    if (row == QuickRow.advanced || row is QuickSectionToggle) {
      return _Fold(label: label, open: open, focused: focused);
    }
    if (row == QuickRow.virtualKeyboard) {
      return ConsoleActionRow(
        icon: quickIcon(row),
        label: label,
        focused: focused,
        disabledReason: reason,
      );
    }
    if (row == QuickRow.optimize) {
      return ConsoleActionRow(
        label: label,
        description: detail,
        trailingText: view.text.isEmpty ? null : view.text,
        focused: focused,
        disabledReason: reason,
      );
    }
    if (view.fraction case final fraction?) {
      final muted =
          row == QuickRow.volume &&
          ref.watch(quickSettingsProvider.select((s) => s.volumeMuted));
      final nis =
          row == QuickRow.sharpness &&
          ref.watch(
            perfMenuProvider.select(
              (p) => p.display.scalingFilter == ScalingFilter.nis,
            ),
          );
      return ConsoleSliderCard(
        icon: switch (row) {
          QuickRow.brightness => quickIcon(row),
          QuickRow.volume => muted ? LucideIcons.volumeX : quickIcon(row),
          _ => null,
        },
        label: row == QuickRow.sharpness
            ? strings.text(nis ? 'NIS sharpness' : 'FSR sharpness')
            : label,
        value: fraction,
        max: 1,
        displayValue: view.text,
        focused: focused,
        disabledReason: reason,
        onChanged: touch == null
            ? null
            : (fraction) => touch(QuickLevel(row, fraction)),
      );
    }
    if (view.toggle case final on?) {
      return Semantics(
        toggled: on,
        child: ConsoleToggleRow(
          label: label,
          checked: on,
          description: detail,
          focused: focused,
          disabledReason: reason,
        ),
      );
    }
    switch (row) {
      case QuickRow.scope:
        final (:scope, :title) = ref.watch(
          perfMenuProvider.select(
            (p) => (
              scope: p.targetAppId == null ? PerfScope.defaults : p.scope,
              title: p.hasGame ? p.appTitle ?? '' : null,
            ),
          ),
        );
        return _segments<PerfScope>(
          focused: focused,
          reason: reason,
          value: scope,
          options: {
            PerfScope.defaults: strings.text('Default profile'),
            PerfScope.game: switch (title) {
              null => strings.text('No game running'),
              '' => strings.text('Game profile'),
              final title => title,
            },
          },
          touch: touch,
        );
      case QuickRow.performance:
        final (:profiles, :current) = ref.watch(
          quickSettingsProvider.select(
            (s) => (profiles: ValueList(s.profiles), current: s.profile),
          ),
        );
        if (profiles.isEmpty) {
          return ConsoleStepperRow(
            label: label,
            valueText: '—',
            focused: focused,
            disabledReason: reason,
          );
        }
        return _segments<String>(
          focused: focused,
          reason: reason,
          value: current,
          options: {for (final id in profiles) id: quickModeLabel(strings, id)},
          touch: touch,
        );
      case QuickRow.scalingFilter:
        return _segments<ScalingFilter>(
          label: label,
          focused: focused,
          reason: reason,
          value: ref.watch(
            perfMenuProvider.select((p) => p.display.scalingFilter),
          ),
          options: {
            for (final filter in ScalingFilter.values)
              filter: quickFilterLabel(strings, filter),
          },
          touch: touch,
        );
      case QuickRow.overlay:
        return _segments<PerfOverlayLevel>(
          label: label,
          focused: focused,
          reason: reason,
          value: ref.watch(perfMenuProvider.select((p) => p.overlay)),
          options: {
            for (final level in PerfOverlayLevel.values)
              level: quickStatsLabel(strings, level),
          },
          touch: touch,
        );
      case QuickPin(:final option) when _segmentedPin(option):
        return _segments<String>(
          label: label,
          focused: focused,
          reason: reason,
          value: ref.watch(quickEnhancementsProvider.select((v) => v[option])),
          options: {
            for (final choice in option.choices)
              choice.id: quickChoiceLabel(strings, option, choice),
          },
          touch: touch,
        );
      default:
        final output = row == QuickRow.audioOutput
            ? ref.watch(quickMachineProvider.select((m) => m.audioRoute?.kind))
            : null;
        return ConsoleStepperRow(
          icon: output == null ? null : audioRouteIcon(output),
          label: label,
          valueText: view.text,
          description: detail,
          focused: focused,
          disabledReason: reason,
          onPrev: touch == null ? null : () => touch(QuickStep(row, -1)),
          onNext: touch == null ? null : () => touch(QuickStep(row, 1)),
        );
    }
  }

  /// No segment is lit while [value] is unknown.
  Widget _segments<T extends Object>({
    String? label,
    required bool focused,
    required String? reason,
    required T? value,
    required Map<T, String> options,
    required ValueChanged<QuickTouch>? touch,
  }) => ConsoleSegmentedControl<T?>(
    label: label,
    options: [
      for (final MapEntry(key: value, value: label) in options.entries)
        ConsoleSegmentedOption(value: value, label: label),
    ],
    value: value,
    focused: focused,
    disabledReason: reason,
    onChanged: touch == null
        ? null
        : (picked) => touch(QuickChoice(row, picked!)),
  );
}

/// Header of a fold: its name, then a chevron.
class _Fold extends StatelessWidget {
  const _Fold({required this.label, required this.open, required this.focused});

  final String label;
  final bool open;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ConsoleCard(
      focused: focused,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleRowLabel,
            ),
          ),
          QuickFoldChevron(open: open),
        ],
      ),
    );
  }
}

class QuickFoldChevron extends StatelessWidget {
  const QuickFoldChevron({super.key, required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Icon(
      open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
      size: style.surfaces.consoleChevronSize,
      color: open ? style.colors.rowIcon : style.colors.tileStatus,
    );
  }
}
