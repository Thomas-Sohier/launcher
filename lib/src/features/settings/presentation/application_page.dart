// The sub-page of an added application: its cover, name and command, then its
// whole configuration as the same rows as the rest of Settings.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_cover.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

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
        settingsNavProvider.select((n) => (n.onContent, n.rowIndex)),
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
    if (!nav.onContent || nav.subPage == null) return;
    final duration = animate
        ? context.style.settings.scrollAnimation
        : Duration.zero;
    if (nav.rowIndex == 0) {
      if (animate) {
        _scroll.animateTo(0, duration: duration, curve: Curves.easeOutCubic);
      } else {
        _scroll.jumpTo(0);
      }
      return;
    }
    final target = _keys.elementAtOrNull(nav.rowIndex)?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .5,
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final entry = widget.entry;
    return Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: context.style.settings.contentPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageBreadcrumb(
              parent: strings.text('Applications'),
              current: entry.title,
            ),
            SubPageHeader(
              cover: ApplicationCover(
                entry: entry,
                size: context.style.settings.headerCoverSize,
              ),
              title: entry.title,
              detail: commandLine(entry),
            ),
            for (var i = 0; i < kApplicationRows.length; i++) ...[
              if (kApplicationRows[i].section case final section?)
                SectionHeading(label: strings.text(section)),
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
        ? (fixed.onContent && fixed.rowIndex == index, fixed.editValue)
        : ref.watch(
            settingsNavProvider.select((n) {
              final selected = n.onContent && n.rowIndex == index;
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

/// Adapts a row of the application schema to [SettingRow].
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
    final strings = context.launcher.strings;
    final description = def.description;
    final browses = def.kind == ApplicationRowKind.browse;
    return SettingRow(
      label: strings.text(def.label),
      description: selected && description != null
          ? strings.text(description)
          : null,
      selected: selected,
      enabled: def.isEnabled(entry),
      showRule: showRule,
      navigates: browses,
      flexibleValue: def.kind == ApplicationRowKind.text || browses,
      value: _value(context),
    );
  }

  Widget _value(BuildContext context) {
    final strings = context.launcher.strings;
    final editor = def.editor;
    if (def.kind == ApplicationRowKind.toggle) {
      return ToggleSwitch(on: entry.fullscreen);
    }
    if (editor != null) {
      final position = editor.position(entry);
      if (editValue case final edited?) {
        return ValueStepper(
          text: editor.label(entry, edited, strings),
          widestTexts: editor.labels(entry, strings),
          canDecrease: edited > editor.min(entry),
          canIncrease: edited < editor.max(entry),
        );
      }
      return SettingValue(
        text: editor.label(entry, position, strings),
        chevrons: true,
        selected: selected,
      );
    }
    return SettingValue(
      text: def.value?.call(entry, strings) ?? '',
      selected: selected,
    );
  }
}
