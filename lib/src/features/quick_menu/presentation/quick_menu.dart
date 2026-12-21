// Quick menu: a console-style panel on the right edge, two tabs (Quick,
// Performance; L / R). Same language as the Guide dialogs (graphite panel,
// shared focus frame, button hints); the rows are sliders (brightness,
// volume, TDP, GPU, sharpness) and pickers (scope, HUD, FPS, profile, filter). A row the
// system cannot drive is greyed out and says so.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

class QuickMenu extends ConsumerWidget {
  const QuickMenu({super.key});

  static const _icons = <QuickRow, IconData>{
    QuickRow.brightness: Icons.light_mode_rounded,
    QuickRow.volume: Icons.volume_up_rounded,
    QuickRow.wifi: Icons.wifi_rounded,
    QuickRow.bluetooth: Icons.bluetooth_rounded,
    QuickRow.airplane: Icons.airplanemode_active_rounded,
    QuickRow.scope: Icons.sports_esports_rounded,
    QuickRow.overlay: Icons.monitor_heart_rounded,
    QuickRow.fpsLimit: Icons.timer_rounded,
    QuickRow.performance: Icons.speed_rounded,
    QuickRow.tdp: Icons.memory_rounded,
    QuickRow.gpuClock: Icons.developer_board_rounded,
    QuickRow.scalingFilter: Icons.aspect_ratio_rounded,
    QuickRow.sharpness: Icons.deblur_rounded,
  };

  static const _labels = <QuickRow, String>{
    QuickRow.brightness: 'Brightness',
    QuickRow.volume: 'Volume',
    QuickRow.wifi: 'Wi-Fi',
    QuickRow.bluetooth: 'Bluetooth',
    QuickRow.airplane: 'Airplane mode',
    QuickRow.scope: 'Scope',
    QuickRow.overlay: 'Performance HUD',
    QuickRow.fpsLimit: 'FPS limit',
    QuickRow.performance: 'Performance profile',
    QuickRow.tdp: 'Power limit (TDP)',
    QuickRow.gpuClock: 'GPU clock',
    QuickRow.scalingFilter: 'Upscaling',
    QuickRow.sharpness: 'Sharpness',
  };

  static const _profileLabels = <String, String>{
    'low-power': 'Low power',
    'balanced': 'Balanced',
    'performance': 'Performance',
    'custom': 'Custom',
  };

  static const _overlayLabels = <PerfOverlayLevel, String>{
    PerfOverlayLevel.off: 'HUD hidden',
    PerfOverlayLevel.fps: 'FPS',
    PerfOverlayLevel.compact: 'Compact',
    PerfOverlayLevel.detail: 'Detailed',
  };

  static const _filterLabels = <ScalingFilter, String>{
    ScalingFilter.linear: 'Linear',
    ScalingFilter.nearest: 'Nearest',
    ScalingFilter.fsr: 'FSR',
    ScalingFilter.nis: 'NIS',
    ScalingFilter.pixel: 'Pixel',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(quickMenuProvider);
    if (selected == null) return const SizedBox.shrink();
    final settings = ref.watch(quickSettingsProvider);
    final perf = ref.watch(perfMenuProvider);
    ref.watch(connectivityFollowerProvider);
    final radios = ref.watch(connectivityProvider);
    return ModalScope(
      builder: (context) => _panel(context, selected, settings, perf, radios),
    );
  }

  Widget _panel(
    BuildContext context,
    QuickRow selected,
    QuickSettings settings,
    PerfMenuState perf,
    ConnectivityStatus radios,
  ) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;

    String percent(double? v) => '${((v ?? 0) * 100).round()} %';

    String onOff(bool? on) =>
        strings.text(on ?? false ? 'Turned on' : 'Turned off');

    String valueOf(QuickRow row) => switch (row) {
      QuickRow.brightness => percent(settings.brightness),
      QuickRow.volume => percent(settings.volume),
      QuickRow.wifi => onOff(radios.wifi),
      QuickRow.bluetooth => onOff(radios.bluetooth),
      QuickRow.airplane => onOff(radios.airplane),
      QuickRow.scope =>
        perf.perGame
            ? (perf.appTitle ?? strings.text('This game'))
            : strings.text('Global'),
      QuickRow.overlay => strings.text(
        _overlayLabels[perf.overlay] ?? 'HUD hidden',
      ),
      QuickRow.fpsLimit =>
        (perf.display.fpsLimit ?? 0) == 0
            ? strings.text('No limit')
            : '${perf.display.fpsLimit} FPS',
      QuickRow.performance => strings.text(
        _profileLabels[settings.profile] ?? settings.profile ?? '',
      ),
      QuickRow.tdp => '${settings.tdp?.current ?? 0} W',
      QuickRow.gpuClock =>
        settings.gpuClock?.manual ?? false
            ? '${settings.gpuClock!.current} MHz'
            : strings.text('Automatic'),
      QuickRow.scalingFilter => strings.text(
        _filterLabels[perf.display.scalingFilter] ?? '',
      ),
      QuickRow.sharpness => '${perf.display.sharpness ?? 0}',
    };

    double? fractionOf(QuickRow row) => switch (row) {
      QuickRow.brightness => settings.brightness,
      QuickRow.volume => settings.volume,
      QuickRow.tdp =>
        settings.tdp == null || settings.tdp!.max == settings.tdp!.min
            ? null
            : (settings.tdp!.current - settings.tdp!.min) /
                  (settings.tdp!.max - settings.tdp!.min),
      QuickRow.gpuClock =>
        settings.gpuClock == null ||
                !settings.gpuClock!.manual ||
                settings.gpuClock!.max == settings.gpuClock!.min
            ? null
            : (settings.gpuClock!.current - settings.gpuClock!.min) /
                  (settings.gpuClock!.max - settings.gpuClock!.min),
      QuickRow.sharpness =>
        perf.display.sharpness == null
            ? null
            : perf.display.sharpness! / DisplayPerfPort.maxSharpness,
      _ => null,
    };

    final tab = selected.tab;
    return ModalPanel(
      side: true,
      header: ModalHeader(
        icon: Icons.tune_rounded,
        content: Row(
          children: [
            _TabTitle(
              label: strings.text('Quick'),
              active: tab == QuickTab.quick,
              tab: QuickTab.quick,
            ),
            SizedBox(width: modal.headerIconGap),
            _TabTitle(
              label: strings.text('Performance'),
              active: tab == QuickTab.performance,
              tab: QuickTab.performance,
            ),
          ],
        ),
      ),
      body: [
        SizedBox(height: modal.itemInset),
        for (final row in QuickRow.values)
          if (row.tab == tab)
            _QuickItem(
              row: row,
              icon: _icons[row]!,
              label: strings.text(_labels[row]!),
              value: rowEnabled(row, settings, perf, radios)
                  ? valueOf(row)
                  : strings.text('Unavailable'),
              fraction: fractionOf(row),
              enabled: rowEnabled(row, settings, perf, radios),
            ),
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        ControllerHint(button: 'L R', label: strings.text('Tabs')),
        ControllerHint(
          button: ControllerButtonGlyph.leftRight,
          label: strings.text('Adjust'),
        ),
        if (const {
          QuickRow.wifi,
          QuickRow.bluetooth,
          QuickRow.airplane,
        }.contains(selected))
          ControllerHint(button: 'A', label: strings.text('Toggle')),
        if (selected == QuickRow.scope && perf.hasOverride)
          ControllerHint(button: 'A', label: strings.text('Reset to global')),
      ],
    );
  }
}

/// A tab title in the header: the current one in the title role with an accent
/// bar, the other dimmed. A tap on touch screens switches to it.
class _TabTitle extends StatelessWidget {
  const _TabTitle({
    required this.label,
    required this.active,
    required this.tab,
  });

  final String label;
  final bool active;
  final QuickTab tab;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final title = IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            maxLines: 1,
            style: modal.tabTitle(style.text.dialogTitle, active: active),
          ),
          SizedBox(height: modal.tabIndicatorGap),
          // The current tab wears an accent bar; the others keep its place.
          AnimatedContainer(
            duration: modal.animation,
            height: modal.tabIndicatorHeight,
            decoration: style.surfaces.tabIndicator(active: active),
          ),
        ],
      ),
    );
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return title;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTouch(TouchItem(TouchArea.choice, tab)),
      child: title,
    );
  }
}

class _QuickItem extends ConsumerWidget {
  const _QuickItem({
    required this.row,
    required this.icon,
    required this.label,
    required this.value,
    required this.fraction,
    required this.enabled,
  });

  final QuickRow row;
  final IconData icon;
  final String label;
  final String value;
  final double? fraction;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final style = context.style;
    final modal = style.modal;
    final base = enabled
        ? style.colors.onSurface
        : style.colors.onSurfaceDisabled;

    final item = Padding(
      padding: modal.itemMargin,
      child: FocusFrame(
        active: highlighted && enabled,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          padding: modal.itemPaddingTall,
          decoration: style.surfaces.menuRow(focused: highlighted && enabled),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: base, size: modal.itemIconSize),
                  SizedBox(width: modal.itemIconGap),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.menuItem.copyWith(color: base),
                    ),
                  ),
                  Text(
                    value,
                    style: style.text.menuItemValue.copyWith(color: base),
                  ),
                ],
              ),
              if (fraction != null && enabled) ...[
                SizedBox(height: modal.sliderGap),
                ClipRRect(
                  borderRadius: style.radii.borderSmall,
                  child: LinearProgressIndicator(
                    value: fraction!.clamp(0.0, 1.0),
                    minHeight: modal.sliderHeight,
                    color: style.colors.accent,
                    backgroundColor: style.colors.divider,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    // Touch: a first tap selects the row; on the selected row the left half
    // is ← and the right half →, like the D-pad on the value.
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null || !enabled) return item;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        if (!highlighted) {
          onTouch(TouchItem(TouchArea.choice, row));
          return;
        }
        final width = context.size?.width ?? 0;
        onTouch(
          TouchKey(
            details.localPosition.dx < width / 2 ? NavKey.left : NavKey.right,
          ),
        );
      },
      child: item,
    );
  }
}
