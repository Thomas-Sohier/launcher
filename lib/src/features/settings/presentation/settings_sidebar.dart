// Left navigation sidebar of Settings, keeping the open category scrolled into
// view.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// The categories may not all fit (large interface on a small screen): the
/// open one is kept in view.
class SettingsSidebar extends ConsumerStatefulWidget {
  const SettingsSidebar({
    super.key,
    required this.fixedNav,
    required this.fixedStructure,
  });

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

  /// Structure frozen for previews; null follows [settingsViewProvider].
  final SettingsStructure? fixedStructure;

  @override
  ConsumerState<SettingsSidebar> createState() => _SettingsSidebarState();
}

class _SettingsSidebarState extends ConsumerState<SettingsSidebar> {
  final _keys = [for (final _ in kSettingsSchema) GlobalKey()];

  @override
  void initState() {
    super.initState();
    final fixed = widget.fixedNav;
    _reveal(
      fixed?.categoryIndex ?? ref.read(settingsNavProvider).categoryIndex,
    );
    // The list does not rebuild when another category opens (each entry
    // does), so the scroll follows through a listener.
    if (fixed == null) {
      ref.listenManual(
        settingsNavProvider.select((n) => n.categoryIndex),
        (_, category) => _reveal(category),
      );
    }
  }

  @override
  void didUpdateWidget(covariant SettingsSidebar old) {
    super.didUpdateWidget(old);
    final category = widget.fixedNav?.categoryIndex;
    if (category != null && category != old.fixedNav?.categoryIndex) {
      _reveal(category);
    }
  }

  void _reveal(int category) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _keys.elementAtOrNull(category)?.currentContext;
      if (target == null) return;
      final box = target.findRenderObject();
      if (box == null || !box.attached) return;
      final position = Scrollable.of(target).position;
      // Only as far as needed: nothing moves while everything fits.
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final SettingsStructure structure =
        widget.fixedStructure ??
        ref.watch(settingsViewProvider.select((v) => v.structure));
    final items = <Widget>[];
    String? lastZone;
    for (var i = 0; i < kSettingsSchema.length; i++) {
      final category = kSettingsSchema[i];
      if (!category.isShown(structure.capabilities)) {
        continue;
      }
      if (category.zone != lastZone) {
        items.add(
          SidebarSectionHeading(
            label: strings.text(category.zone),
            first: lastZone == null,
          ),
        );
        lastZone = category.zone;
      }
      items.add(
        KeyedSubtree(
          key: _keys[i],
          child: _SidebarCategory(fixedNav: widget.fixedNav, index: i),
        ),
      );
    }
    return ColoredBox(
      color: style.colors.chrome,
      child: SingleChildScrollView(
        padding: style.settings.sidebarPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: items,
        ),
      ),
    );
  }
}

/// One category: subscribes only to whether it is the open one, so changing
/// category rebuilds the two concerned.
class _SidebarCategory extends ConsumerWidget {
  const _SidebarCategory({required this.fixedNav, required this.index});

  final SettingsNavState? fixedNav;
  final int index;

  (bool, bool) _state(SettingsNavState nav) {
    final current = nav.categoryIndex == index;
    return (current, current && nav.onContent);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fixedNav;
    final (current, dimmed) = fixed != null
        ? _state(fixed)
        : ref.watch(settingsNavProvider.select(_state));
    final category = kSettingsSchema[index];
    final hasBadge =
        fixed == null &&
        category.id == SettingsCategoryId.system &&
        ref.watch(hasUpdateAvailableProvider);
    return Touchable(
      target: TouchItem(TouchArea.settingsCategory, index),
      child: SidebarItem(
        title: context.launcher.strings.text(category.label),
        icon: category.icon,
        isCurrent: current,
        dimmed: dimmed,
        hasBadge: hasBadge,
      ),
    );
  }
}
