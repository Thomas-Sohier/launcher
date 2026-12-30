// The sub-page of an added application: its cover, name and command, then its
// whole configuration as rounded console cards matching the rest of Settings.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/shared/navigation/focus_scroll_tracker.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class ApplicationPage extends ConsumerStatefulWidget {
  const ApplicationPage({
    super.key,
    this.fixedNav,
    this.fixedPlayTimes,
    required this.entry,
    required this.settings,
  });

  /// Navigation and play times frozen for previews.
  final SettingsNavState? fixedNav;
  final Map<String, Duration>? fixedPlayTimes;
  final MenuEntry entry;
  final Settings settings;

  @override
  ConsumerState<ApplicationPage> createState() => _ApplicationPageState();
}

class _ApplicationPageState extends ConsumerState<ApplicationPage> {
  final FocusScrollTracker _scroll = FocusScrollTracker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    if (widget.fixedNav == null) {
      ref.listenManual(
        settingsNavProvider.select((n) => n.rowIndex),
        (_, _) =>
            WidgetsBinding.instance.addPostFrameCallback((_) => _follow(true)),
      );
    }
  }

  @override
  void didUpdateWidget(covariant ApplicationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entry.id != oldWidget.entry.id) {
      _scroll.resetKeys();
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    } else if (widget.fixedNav?.rowIndex != oldWidget.fixedNav?.rowIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    }
  }

  /// Scrolls to the focused row; the first one goes back to the top so the
  /// header stays visible.
  void _follow(bool animate) {
    if (!mounted) return;
    final SettingsNavState nav =
        widget.fixedNav ?? ref.read(settingsNavProvider);
    if (nav.subPage == null) return;
    _scroll.scrollTo(
      nav.rowIndex,
      context: context,
      animate: animate,
      alignment: .5,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final entry = widget.entry;
    final tile = manualCatalogId(entry.id);
    final Duration? played = widget.fixedNav == null
        ? ref.watch(playTimeProvider.select((t) => (t.value ?? const {})[tile]))
        : (widget.fixedPlayTimes ?? const {})[tile];
    final sectionGap = SizedBox(height: surfaces.consoleSectionGap);
    _scroll.pruneTo(kApplicationRows.length);
    return LauncherScrollbar(
      controller: _scroll.controller,
      child: SingleChildScrollView(
        controller: _scroll.controller,
        padding: style.settings.contentPadding,
        child: SettingsColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsCategoryHeading(SettingsCategoryId.applications),
              SettingsBreadcrumb(
                parent: strings.text('Applications'),
                title: entry.title,
                trailing: played == null ? null : strings.playedFor(played),
              ),
              sectionGap,
              _Header(entry: entry),
              for (final (index, def) in kApplicationRows.indexed) ...[
                if (def.section case final section?) ...[
                  sectionGap,
                  if (index > 0) ...[const Rule(), sectionGap],
                  ConsoleSectionLabel(strings.text(section)),
                ],
                SizedBox(height: surfaces.consoleRowGap),
                KeyedSubtree(
                  key: _scroll.keyFor(index),
                  child: _ApplicationRowHost(
                    fixedNav: widget.fixedNav,
                    entry: entry,
                    settings: widget.settings,
                    index: index,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Cover, name, source and full command.
class _Header extends StatelessWidget {
  const _Header({required this.entry});

  final MenuEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return DecoratedBox(
      decoration: style.surfaces.consoleGroupCard(focused: false),
      child: Padding(
        padding: settings.profileCardPadding,
        child: Row(
          children: [
            OutlinedCover(title: entry.title, picture: entry.icon, large: true),
            SizedBox(width: style.surfaces.consoleSectionGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ApplicationTitle(
                    title: entry.title,
                    badge: entry.badge,
                    large: true,
                  ),
                  SizedBox(height: settings.headerLineGap),
                  Text(
                    applicationSource(entry, context.launcher.strings),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleScreenSubtitle,
                  ),
                  SizedBox(height: settings.codeGap),
                  DecoratedBox(
                    decoration: style.surfaces.codeBlock,
                    child: Padding(
                      padding: settings.codePadding,
                      child: Text(
                        commandLine(entry),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleBarFigure,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row: subscribes only to whether it holds the cursor and, then, to the
/// value being edited.
class _ApplicationRowHost extends ConsumerWidget {
  const _ApplicationRowHost({
    required this.fixedNav,
    required this.entry,
    required this.settings,
    required this.index,
  });

  final SettingsNavState? fixedNav;
  final MenuEntry entry;
  final Settings settings;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    (bool, int?) cursor(SettingsNavState nav) {
      final selected = nav.rowIndex == index;
      return (selected, selected ? nav.editValue : null);
    }

    final fixed = fixedNav;
    final (selected, editValue) = fixed != null
        ? cursor(fixed)
        : ref.watch(settingsNavProvider.select(cursor));
    final def = kApplicationRows[index];

    void step(int direction) {
      final editor = def.editor!;
      if (!claimSettingsRow(ref, index)) return;
      final position = (editValue ?? editor.position(entry)) + direction;
      unawaited(
        ref
            .read(settingsActionsProvider)
            .saveApplicationEdit(
              entry.id,
              def,
              position.clamp(editor.min(entry), editor.max(entry)),
            ),
      );
    }

    final tile = ApplicationRowTile(
      def: def,
      entry: entry,
      settings: settings,
      selected: selected,
      editValue: editValue,
      onStep: fixed == null ? step : null,
    );
    if (!def.isEnabled(entry, settings)) return tile;
    return Touchable(
      target: TouchItem(TouchArea.settingsRow, index),
      child: tile,
    );
  }
}

/// A row of the application schema, by its kind.
class ApplicationRowTile extends ConsumerWidget {
  const ApplicationRowTile({
    super.key,
    required this.def,
    required this.entry,
    required this.settings,
    required this.selected,
    this.editValue,
    this.onStep,
  });

  final ApplicationRowDef def;
  final MenuEntry entry;
  final Settings settings;
  final bool selected;

  /// Editor position being set; null when the row is not being edited.
  final int? editValue;

  /// One value down or up with the finger.
  final ValueChanged<int>? onStep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final reason = def.unavailable?.call(entry, settings);
    final onStep = reason == null ? this.onStep : null;
    ({String value, VoidCallback? onPrev, VoidCallback? onNext})? step;
    if (def.editor case final editor?) {
      final position = editValue ?? editor.position(entry);
      step = (
        value: editor.label(entry, position, strings),
        onPrev: onStep == null || position <= editor.min(entry)
            ? null
            : () => onStep(-1),
        onNext: onStep == null || position >= editor.max(entry)
            ? null
            : () => onStep(1),
      );
    }
    String? trailing = def.value?.call(entry, strings);
    if (def.field == ApplicationField.image) {
      final tileId = manualCatalogId(entry.id);
      final meta = ref.watch(
        gameMetadataProvider.select((m) => m.value?[tileId]),
      );
      trailing = meta?.steamAppId != null
          ? 'Steam #${meta!.steamAppId}'
          : meta?.steamGridDbId != null
          ? 'SGDB #${meta!.steamGridDbId}'
          : null;
    }
    return RowControl(
      label: def.labelFor(entry, strings),
      description: def.descriptionFor(entry, strings),
      icon: def.icon,
      step: step,
      on: def.on?.call(entry, settings),
      trailingText: trailing,
      destructive: def.kind == ApplicationRowKind.remove,
      focused: selected,
      disabledReason: reason == null ? null : strings.text(reason),
    );
  }
}
