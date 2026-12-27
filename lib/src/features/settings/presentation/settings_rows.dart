// The one way a Settings category is drawn: from its schema, one drawn row per
// schema row, in the same order. Focus order, scrolling to the focused row, A,
// ←/→ and touch then follow by themselves.
//
// To put a category on it:
//
//  1. Describe every control in `settings_schema.dart`, in the order it is
//     displayed (section labels are `isSectionHeading` rows; `divided: false`
//     for no rule above one):
//       - a setting of the configuration: `toggle:` or `editor:`;
//       - a value the machine keeps: `machine:` + `machineEditor:` (add a
//         `MachineSetting`, its reading in `MachineValues` and its write in
//         `SettingsActions._saveMachine`), or a `SettingsRowAction` read by
//         `RowDef.switchState` for a switch (list it in `RowDef.isSwitch`);
//       - something that opens or runs: `action:` (+ `navigates`/`isCommand`);
//       - `look:` slider, segments or swatches instead of the default stepper;
//       - `unavailable:` returns the reason (AppStrings key) a row is dimmed:
//         it stays in place and takes the cursor, A plays the boundary sound;
//       - `title:` what is displayed, when `label` only names the row;
//       - `underSwitch:` the details of a switch, in a box under it, absent
//         while it is off;
//       - on a heading, `value:` is a summary at the end of its line;
//       - `needs:` hides a row the machine will never have, `enabledWhen:`
//         one that has no effect under the current settings.
//  2. That is all: `settings_page.dart` draws `const SettingsRows()` for it.
//     For a page that is not only plain rows, return your own section there:
//
//       SettingsRows(
//         builders: {
//           // Own drawing of one row. Use `row.focused`, `row.value`, `row.on`,
//           // `row.disabledReason`… and `row.onChanged` for the finger.
//           'Wi-Fi': (context, row) => MyNetworkCard(focused: row.focused),
//         },
//         // Drawn above a row or heading; takes no focus.
//         before: {'Battery': const MyGauge()},
//         // At the right end of a heading.
//         trailing: {'Folders': const MyCount()},
//       )
//
// Never save from a widget nor wrap a row in a gesture: a tap goes through
// `Touchable` like A (it flips a switch at once, selects then opens the rest),
// and `row.onChanged` writes through `SettingsActions` (debounced for a slider,
// failure in a toast). No `ref` in a builder without checking
// `SettingsRowsScope.of(context).preview`: a preview has no providers.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/application/settings_row_draft.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// What the open pane hands to its rows.
class SettingsRowsScope extends InheritedWidget {
  const SettingsRowsScope({
    super.key,
    required this.rows,
    required this.rowKeys,
    required this.structure,
    required this.settings,
    required this.preview,
    required super.child,
  });

  final List<RowDef> rows;

  /// One per row of [rows]: the pane scrolls to the focused one.
  final List<GlobalKey> rowKeys;
  final SettingsStructure structure;
  final Settings settings;
  final SettingsPreview? preview;

  static SettingsRowsScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsRowsScope>()!;

  bool isShown(int index) =>
      isRowVisibleInList(rows, index, structure.capabilities) &&
      (rows[index].underSwitch?.call(settings) ?? true);

  @override
  bool updateShouldNotify(SettingsRowsScope old) =>
      !identical(rows, old.rows) ||
      !identical(rowKeys, old.rowKeys) ||
      structure != old.structure ||
      settings != old.settings ||
      preview != old.preview;
}

typedef SettingsRowBuilder =
    Widget Function(BuildContext context, SettingsRowState row);

/// Every shown row of the pane, with its section labels, rules and gaps.
class SettingsRows extends StatelessWidget {
  const SettingsRows({
    super.key,
    this.builders = const {},
    this.before = const {},
    this.trailing = const {},
  });

  /// Own drawing of a row, by label.
  final Map<String, SettingsRowBuilder> builders;

  /// Drawn above a row or a heading, by label.
  final Map<String, Widget> before;

  /// At the right end of a heading, by label.
  final Map<String, Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final scope = SettingsRowsScope.of(context);
    final surfaces = context.style.surfaces;
    final rowGap = SizedBox(height: surfaces.consoleRowGap);
    final sectionGap = SizedBox(height: surfaces.consoleSectionGap);
    final children = <Widget>[];
    final boxed = <Widget>[];
    void closeBox() {
      if (boxed.isEmpty) return;
      children.addAll([
        rowGap,
        Container(
          padding: surfaces.consoleDetailsPadding,
          decoration: surfaces.consoleDetails,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.of(boxed),
          ),
        ),
      ]);
      boxed.clear();
    }

    var gap = rowGap;
    for (final (index, def) in scope.rows.indexed) {
      if (!scope.isShown(index)) continue;
      if (def.underSwitch != null) {
        if (boxed.isNotEmpty) boxed.add(rowGap);
        boxed.add(SettingsRow(def.label, builder: builders[def.label]));
        continue;
      }
      closeBox();
      final extra = before[def.label];
      if (def.isSectionHeading) {
        if (children.isNotEmpty) {
          children.add(sectionGap);
          if (def.divided) children.addAll([const Rule(), sectionGap]);
        }
        if (extra != null) children.addAll([extra, sectionGap]);
        // A group without a name: the rule is enough.
        if (def.displayLabel.isEmpty) {
          gap = const SizedBox.shrink();
          continue;
        }
        children.add(switch (trailing[def.label] ??
            (def.value == null ? null : _SectionSummary(def))) {
          final end? => Row(
            children: [
              Expanded(child: SettingsSectionLabel(def)),
              end,
            ],
          ),
          null => SettingsSectionLabel(def),
        });
        gap = def.description == null
            ? rowGap
            : SizedBox(height: surfaces.consoleIconGap);
        continue;
      }
      if (children.isNotEmpty) children.add(gap);
      gap = rowGap;
      if (extra != null) children.addAll([extra, rowGap]);
      children.add(SettingsRow(def.label, builder: builders[def.label]));
    }
    closeBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Label of a group of rows, over its explanation if it has one.
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel(this.def, {super.key});

  final RowDef def;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final label = ConsoleSectionLabel(strings.text(def.displayLabel));
    final description = def.description;
    if (description == null) return label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label,
        SizedBox(height: context.style.surfaces.consoleIconGap),
        Text(
          strings.text(description),
          style: context.style.text.consoleMessage,
        ),
      ],
    );
  }
}

class _SectionSummary extends ConsumerWidget {
  const _SectionSummary(this.def);

  final RowDef def;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = SettingsRowsScope.of(context);
    final strings = context.launcher.strings;
    String read(SettingsView view) => def.value!(view, scope.settings, strings);
    final summary = switch (scope.preview) {
      final preview? => read(preview.view),
      null => ref.watch(settingsViewProvider.select(read)),
    };
    if (summary.isEmpty) return const SizedBox.shrink();
    final style = context.style;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (def.icon case final icon?) ...[
          Icon(
            icon,
            size: style.surfaces.consoleSummaryIconSize,
            color: style.colors.accent,
          ),
          SizedBox(width: style.surfaces.consoleSmallGap),
        ],
        Text(summary, style: style.text.listCount),
      ],
    );
  }
}

/// What a row reads now; compared, so a row only rebuilds for its own reading.
@immutable
class _Reading {
  const _Reading({
    required this.value,
    required this.on,
    required this.position,
    required this.min,
    required this.max,
    required this.reason,
    required this.labels,
  });

  factory _Reading.of(
    RowDef def,
    SettingsView view,
    Settings settings,
    AppStrings strings,
    int? shown,
  ) {
    _Reading edited<S>(RowEditor<S> editor, S source) {
      final position = shown ?? editor.position(source);
      final min = editor.min(source);
      final max = editor.max(source);
      return _Reading(
        value: editor.label(source, position, strings),
        on: null,
        position: position,
        min: min,
        max: max,
        reason: def.unavailable?.call(view),
        labels: def.look == RowLook.segments
            ? [for (var i = 0; i <= max; i++) editor.label(source, i, strings)]
            : const [],
      );
    }

    if (def.machineEditor case final editor?) return edited(editor, view);
    if (def.editor case final editor?) return edited(editor, settings);
    return _Reading(
      value: def.value?.call(view, settings, strings) ?? '',
      on: def.switchState(view, settings),
      position: null,
      min: 0,
      max: 0,
      reason: def.unavailable?.call(view),
      labels: const [],
    );
  }

  final String value;
  final bool? on;
  final int? position;
  final int min;
  final int max;
  final String? reason;
  final List<String> labels;

  @override
  bool operator ==(Object other) =>
      other is _Reading &&
      other.value == value &&
      other.on == on &&
      other.position == position &&
      other.min == min &&
      other.max == max &&
      other.reason == reason &&
      listEquals(other.labels, labels);

  @override
  int get hashCode =>
      Object.hash(value, on, position, min, max, reason, labels.length);
}

/// A row as a builder draws it: texts translated, values current.
@immutable
class SettingsRowState {
  const SettingsRowState({
    required this.def,
    required this.settings,
    required this.label,
    required this.description,
    required this.focused,
    required this.editing,
    required this.enabled,
    required this.disabledReason,
    required this.value,
    required this.on,
    required this.position,
    required this.min,
    required this.max,
    required this.options,
    required this.onChanged,
  });

  final RowDef def;
  final Settings settings;
  final String label;
  final String? description;

  /// The cursor is on the row; [editing]: the arrows change its value.
  final bool focused;
  final bool editing;

  /// False when the current settings leave it without effect (`enabledWhen`).
  final bool enabled;

  /// Why the machine cannot do it; null when it can.
  final String? disabledReason;

  /// The value as text, at [position] when the row has an editor.
  final String value;

  /// State of a switch; null when the row is not one.
  final bool? on;

  /// Position of the editor being shown: the one being set if any.
  final int? position;
  final int min;
  final int max;

  /// Texts of the choices of a [RowLook.segments] row, by position.
  final List<String> options;

  /// Sets a position with the finger; null when nothing can be set.
  final ValueChanged<int>? onChanged;

  int get step => def.machineEditor?.step ?? def.editor?.step ?? 1;

  /// One step down or up; null at the bound.
  VoidCallback? stepBy(int direction) {
    final position = this.position;
    final onChanged = this.onChanged;
    if (position == null || onChanged == null) return null;
    final next = (position + direction * step).clamp(min, max);
    return next == position ? null : () => onChanged(next);
  }
}

/// The row [label] of the pane: key, touch, focus and value come from the
/// schema. It subscribes only to its own cursor, value and reading.
class SettingsRow extends ConsumerWidget {
  const SettingsRow(this.label, {super.key, this.builder});

  final String label;

  /// Null draws the standard row ([SettingRowTile]).
  final SettingsRowBuilder? builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = SettingsRowsScope.of(context);
    final index = scope.rows.indexWhere(
      (row) => row.label == label && !row.isSectionHeading,
    );
    assert(index >= 0, 'No row "$label" in this category of the schema');
    if (index < 0 || !scope.isShown(index)) return const SizedBox.shrink();
    final def = scope.rows[index];
    final strings = context.launcher.strings;
    final preview = scope.preview;

    (bool, int?) cursor(SettingsNavState nav) {
      final selected = nav.rowIndex == index;
      return (selected, selected ? nav.editValue : null);
    }

    final (focused, editValue) = preview != null
        ? cursor(preview.nav)
        : ref.watch(settingsNavProvider.select(cursor));
    final draft = preview != null
        ? null
        : ref.watch(
            settingsRowDraftProvider.select(
              (d) => identical(d?.row, def) ? d?.position : null,
            ),
          );
    // InputPlumber keeps this one, not the configuration.
    final settings = preview == null && def.label == 'Virtual controller'
        ? scope.settings.copyWith(
            targetGamepad: ref.watch(globalTargetGamepadProvider),
          )
        : scope.settings;
    // The System information rows report the display the kiosk runs on: only
    // the screen knows its size.
    final screenSize =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    _Reading read(SettingsView view) =>
        _Reading.of(def, view, settings, strings, editValue ?? draft);
    final reading = preview != null
        ? read(preview.view)
        : ref.watch(
            settingsViewProvider.select(
              (v) => read(v.withScreenSize(screenSize)),
            ),
          );
    final enabled = def.isEnabled(settings);

    void change(int position) {
      final nav = ref.read(settingsNavProvider);
      final notifier = ref.read(settingsNavProvider.notifier);
      switch (nav.activity) {
        case Browsing():
          notifier.selectRow(index);
        case EditingValue() when nav.rowIndex == index:
          notifier.stopEditing();
        case EditingValue() || LearningButton():
          return;
      }
      ref.read(settingsRowDraftProvider.notifier).put(def, position);
    }

    final row = SettingsRowState(
      def: def,
      settings: settings,
      label: strings.text(def.displayLabel),
      description: switch (def.description) {
        final description? => strings.text(description),
        null => null,
      },
      focused: focused,
      editing: editValue != null,
      enabled: enabled,
      disabledReason: switch (reading.reason) {
        final reason? => strings.text(reason),
        null => null,
      },
      value: reading.value,
      on: reading.on,
      position: reading.position,
      min: reading.min,
      max: reading.max,
      options: reading.labels,
      onChanged:
          preview != null ||
              !enabled ||
              reading.reason != null ||
              reading.position == null
          ? null
          : change,
    );
    return KeyedSubtree(
      key: scope.rowKeys[index],
      child: Touchable(
        target: TouchItem(TouchArea.settingsRow, index),
        child: FocusFrame(
          active: focused,
          outline: false,
          child: builder?.call(context, row) ?? SettingRowTile(row: row),
        ),
      ),
    );
  }
}
