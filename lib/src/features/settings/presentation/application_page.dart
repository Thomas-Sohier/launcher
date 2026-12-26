// The sub-page of an added application: its cover, name and command, then its
// whole configuration as rounded console cards matching the rest of Settings.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/application_cover.dart';

class ApplicationPage extends ConsumerStatefulWidget {
  const ApplicationPage({super.key, this.fixedNav, required this.entry});

  /// Navigation frozen for previews.
  final SettingsNavState? fixedNav;
  final MenuEntry entry;

  @override
  ConsumerState<ApplicationPage> createState() => _ApplicationPageState();
}

class _ApplicationPageState extends ConsumerState<ApplicationPage> {
  final ScrollController _scroll = ScrollController();
  final _keys = [for (final _ in kApplicationRows) GlobalKey()];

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

  /// Scrolls to the focused row; the first one goes back to the top so the
  /// header stays visible.
  void _follow(bool animate) {
    if (!mounted || !_scroll.hasClients) return;
    final SettingsNavState nav =
        widget.fixedNav ?? ref.read(settingsNavProvider);
    final row = nav.rowIndex;
    if (row == null || nav.subPage == null) return;
    // Without animation: opened there, not scrolled there.
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    if (row == 0) {
      _scroll.scrollTo(0, motion: motion);
      return;
    }
    final target = _keys.elementAtOrNull(row)?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .5,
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
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final entry = widget.entry;
    final coverSize = style.settings.thumbnailSize;
    return Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: style.settings.contentPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConsoleCategoryHeading(
              icon: Icons.apps_rounded,
              parent: strings.text('Applications'),
              title: entry.title,
            ),
            ConsoleCard(
              padding: EdgeInsets.all(surfaces.consoleSectionGap * .85),
              child: Row(
                children: [
                  ApplicationCover(
                    title: entry.title,
                    picture: entry.icon,
                    size: coverSize,
                  ),
                  SizedBox(width: surfaces.consoleInlineGap * 1.5),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.text.consoleTopBarTitle,
                              ),
                            ),
                            if (entry.badge case final badge?
                                when badge.isNotEmpty) ...[
                              SizedBox(width: surfaces.consoleInlineGap),
                              Text(
                                badge,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.text.consoleTileStatus.copyWith(
                                  color: colors.textSubtle,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (entry.subtitle case final sub?
                            when sub.isNotEmpty) ...[
                          SizedBox(height: surfaces.consoleSmallGap * .35),
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.consoleRowDescription,
                          ),
                        ],
                        SizedBox(height: surfaces.consoleSmallGap * .8),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: surfaces.consoleInlineGap,
                            vertical: surfaces.consoleSmallGap * .6,
                          ),
                          decoration: surfaces.consoleSegmentedTrack,
                          child: Text(
                            commandLine(entry),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.consoleSubtitleMono.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < kApplicationRows.length; i++) ...[
              if (kApplicationRows[i].section case final section?) ...[
                SizedBox(height: surfaces.consoleSectionGap * .8),
                ConsoleSectionLabel(strings.text(section)),
                SizedBox(height: surfaces.consoleRowGap),
              ],
              KeyedSubtree(
                key: _keys[i],
                child: _ApplicationRowHost(
                  fixedNav: widget.fixedNav,
                  entry: entry,
                  index: i,
                ),
              ),
            ],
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
    required this.index,
  });

  final SettingsNavState? fixedNav;
  final MenuEntry entry;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fixedNav;
    final (selected, editValue) = fixed != null
        ? (fixed.rowIndex == index, fixed.editValue)
        : ref.watch(
            settingsNavProvider.select((n) {
              final selected = n.rowIndex == index;
              return (selected, selected ? n.editValue : null);
            }),
          );
    final def = kApplicationRows[index];
    final enabled = def.isEnabled(entry);
    final next = kApplicationRows.elementAtOrNull(index + 1);
    final tile = ApplicationRowTile(
      def: def,
      entry: entry,
      selected: selected,
      editValue: selected ? editValue : null,
      showRule: next != null && next.section == null,
    );
    return enabled
        ? Touchable(
            target: TouchItem(TouchArea.settingsRow, index),
            child: tile,
          )
        : tile;
  }
}

/// Adapts a row of the application schema to rounded console cards.
class ApplicationRowTile extends StatelessWidget {
  const ApplicationRowTile({
    super.key,
    required this.def,
    required this.entry,
    required this.selected,
    required this.showRule,
    this.editValue,
  });

  final ApplicationRowDef def;
  final MenuEntry entry;
  final bool selected;
  final bool showRule;

  /// Editor position being set; null when the row does not hold the focus.
  final int? editValue;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final description = def.description;
    final enabled = def.isEnabled(entry);
    final browses = def.kind == ApplicationRowKind.browse;

    if (def.field == ApplicationField.remove) {
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: ConsoleActionRow(
          icon: Icons.delete_outline_rounded,
          label: strings.text(def.label),
          description: description == null ? null : strings.text(description),
          destructive: true,
          focused: selected,
        ),
      );
    }

    if (def.kind == ApplicationRowKind.toggle) {
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : style.settings.disabledRowOpacity,
          child: ConsoleToggleRow(
            label: strings.text(def.label),
            description: description == null ? null : strings.text(description),
            checked: entry.fullscreen,
            focused: selected,
          ),
        ),
      );
    }

    if (def.editor case final editor?) {
      final pos = editValue ?? editor.position(entry);
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : style.settings.disabledRowOpacity,
          child: ConsoleStepperRow(
            label: strings.text(def.label),
            description: selected && description != null
                ? strings.text(description)
                : null,
            valueText: editor.label(entry, pos, strings),
            focused: selected,
          ),
        ),
      );
    }

    final valueText = def.value?.call(entry, strings) ?? '';
    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: Opacity(
        opacity: enabled ? 1 : style.settings.disabledRowOpacity,
        child: ConsoleCard(
          focused: selected,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings.text(def.label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowLabel,
                    ),
                    if (selected && description != null) ...[
                      SizedBox(height: surfaces.consoleSmallGap * .4),
                      Text(
                        strings.text(description),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowDescription,
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: surfaces.consoleInlineGap),
              Flexible(
                child: Text(
                  valueText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: style.text.consoleValue.copyWith(
                    color: selected || valueText.isNotEmpty
                        ? colors.accent
                        : colors.muted,
                  ),
                ),
              ),
              if (browses) ...[
                SizedBox(width: surfaces.consoleSmallGap),
                Icon(
                  Icons.chevron_right_rounded,
                  size: surfaces.consoleChevronSize,
                  color: selected ? colors.onSurface : colors.muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
