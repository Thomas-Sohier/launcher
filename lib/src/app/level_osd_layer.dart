// The volume / brightness indicator: a small box at the top left of the
// screen, above every surface, built from the toast's surface and the quick
// menu's level bar.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';

/// Reactive display layer of [levelOsdProvider].
class LevelOsdLayer extends ConsumerWidget {
  const LevelOsdLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = ref.watch(levelOsdProvider);
    return LauncherScopeHost(
      child: ModalScope(
        builder: (context) {
          return AnimatedSwitcher(
            duration: context.motion.medium,
            reverseDuration: context.motion.exit,
            transitionBuilder: (child, animation) =>
                FadeTransition(opacity: animation, child: child),
            // Keyed by kind: a new value updates the box in place, only a
            // switch between volume and brightness fades.
            child: level == null
                ? const SizedBox.shrink()
                : LevelOsdBox(key: ValueKey(level.kind), level: level),
          );
        },
      ),
    );
  }
}

/// The box itself, split out so the headless captures can freeze one.
class LevelOsdBox extends StatelessWidget {
  const LevelOsdBox({super.key, required this.level});

  final LevelOsd level;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final value = level.value;
    final icon = switch (level.kind) {
      LevelKind.brightness => Icons.brightness_6_rounded,
      LevelKind.volume when value == 0 => Icons.volume_off_rounded,
      LevelKind.volume when value < .5 => Icons.volume_down_rounded,
      LevelKind.volume => Icons.volume_up_rounded,
    };
    return Padding(
      padding: EdgeInsets.all(modal.osdMargin),
      child: SizedBox(
        width: modal.osdWidth,
        child: DecoratedBox(
          decoration: style.surfaces.toast(
            tone: style.colors.accent,
            error: false,
          ),
          child: Padding(
            padding: modal.osdPadding,
            child: Row(
              children: [
                Icon(icon, color: style.colors.accent, size: modal.osdIconSize),
                SizedBox(width: modal.osdGap),
                Expanded(
                  child: ClipRRect(
                    borderRadius: style.radii.borderSmall,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: value),
                      duration: context.motion.medium,
                      curve: context.motion.standard,
                      builder: (context, level, _) => LinearProgressIndicator(
                        value: level,
                        minHeight: modal.sliderHeight,
                        color: style.colors.accent,
                        backgroundColor: style.colors.divider,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: modal.osdGap),
                Text(
                  '${(value * 100).round()} %',
                  style: style.text.menuItemValue,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
