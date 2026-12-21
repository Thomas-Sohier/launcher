// Quick menu: one console-style panel on the right edge. Brightness, volume
// and the radio tiles, then the performance profile of the game (or the
// default one) with its advanced settings folded away. Same language as the
// Guide panel (graphite, shared focus frame, button hints). A row the machine
// cannot offer is not drawn; which rows exist is decided by `quickLines`.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

const _icons = <QuickRow, IconData>{
  QuickRow.brightness: Icons.light_mode_rounded,
  QuickRow.volume: Icons.volume_up_rounded,
  QuickRow.wifi: Icons.wifi_rounded,
  QuickRow.bluetooth: Icons.bluetooth_rounded,
  QuickRow.airplane: Icons.airplanemode_active_rounded,
  QuickRow.performance: Icons.speed_rounded,
  QuickRow.fpsLimit: Icons.timer_rounded,
  QuickRow.scalingFilter: Icons.aspect_ratio_rounded,
  QuickRow.overlay: Icons.monitor_heart_rounded,
  QuickRow.advanced: Icons.tune_rounded,
  QuickRow.tdp: Icons.bolt_rounded,
  QuickRow.gpuClock: Icons.developer_board_rounded,
  QuickRow.sharpness: Icons.deblur_rounded,
};

const _labels = <QuickRow, String>{
  QuickRow.brightness: 'Brightness',
  QuickRow.volume: 'Volume',
  QuickRow.wifi: 'Wi-Fi',
  QuickRow.bluetooth: 'Bluetooth',
  QuickRow.airplane: 'Airplane',
  QuickRow.performance: 'Mode',
  QuickRow.fpsLimit: 'Frame rate',
  QuickRow.scalingFilter: 'Image',
  QuickRow.overlay: 'Stats',
  QuickRow.advanced: 'Advanced',
  QuickRow.tdp: 'Power (TDP)',
  QuickRow.gpuClock: 'GPU clock',
  QuickRow.sharpness: 'Sharpness',
};

class QuickMenu extends ConsumerWidget {
  const QuickMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(
      quickMenuStateProvider.select(
        (m) => m == null
            ? null
            : (
                advancedOpen: m.advancedOpen,
                loaded: m.loaded,
                inProfile: m.selected.inProfile,
                onRadio: m.selected.isRadio,
                onAdvanced: m.selected == QuickRow.advanced,
              ),
      ),
    );
    if (menu == null) return const SizedBox.shrink();
    final settings = ref.watch(quickSettingsProvider);
    final perf = ref.watch(perfMenuProvider);
    ref.watch(connectivityFollowerProvider);
    final radios = ref.watch(connectivityProvider);
    return ModalScope(
      builder: (context) {
        final strings = context.launcher.strings;
        final style = context.style;
        final modal = style.modal;
        final lines = quickLines(
          settings,
          perf,
          radios,
          advancedOpen: menu.advancedOpen,
        );
        final values = _Values(strings, settings, perf, radios);
        Widget line(List<QuickRow> rows) => rows.first.isRadio
            ? _Tiles(rows: rows, radios: radios)
            : _Row(row: rows.first, values: values, open: menu.advancedOpen);
        final top = [
          for (final l in lines)
            if (!l.first.inProfile) l,
        ];
        final profile = [
          for (final l in lines)
            if (l.first.inProfile) l,
        ];
        // Advanced settings take the room of the upper block, which folds to
        // one line until the selection comes back to it.
        final folded = menu.advancedOpen && menu.inProfile && top.isNotEmpty;

        return ModalPanel(
          placement: ModalPlacement.right,
          statusStrip: const SystemStatusStrip(),
          panelKey: const ValueKey('quick-panel'),
          header: ModalHeader(
            padding: modal.quickHeaderPadding,
            leading: Icon(
              Icons.tune_rounded,
              color: style.colors.accent,
              size: modal.quickHeaderIconSize,
            ),
            title: strings.text('Quick settings'),
          ),
          body: [
            SizedBox(height: modal.itemInset),
            AnimatedSize(
              duration: modal.animation,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: folded
                  ? _Summary(settings: settings, radios: radios)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final l in top) line(l)],
                    ),
            ),
            if (profile.isNotEmpty || menu.loaded) ...[
              SizedBox(height: modal.itemInset),
              const Rule(),
              _SectionHeader(perf: perf),
              if (profile.isEmpty)
                Padding(
                  padding: modal.sectionPadding,
                  child: Text(
                    strings.text(
                      'Performance settings are not available on this machine',
                    ),
                    style: style.text.bodyMuted,
                  ),
                ),
              for (final l in profile) line(l),
            ],
            SizedBox(height: modal.itemInset),
          ],
          hints: [
            if (profile.isNotEmpty)
              ControllerHint(
                button: 'Y',
                label: strings.text(
                  perf.hasGame ? 'Game profile' : 'Default profile',
                ),
              ),
            if (perf.hasOverride)
              ControllerHint(button: 'X', label: strings.text('Reset')),
            if (menu.onRadio)
              ControllerHint(button: 'A', label: strings.text('Toggle')),
            if (menu.onAdvanced)
              ControllerHint(
                button: 'A',
                label: strings.text(menu.advancedOpen ? 'Collapse' : 'Open'),
              ),
            ControllerHint(button: 'B', label: strings.text('Close')),
          ],
        );
      },
    );
  }
}

/// What each row shows.
class _Values {
  const _Values(this.strings, this.settings, this.perf, this.radios);

  final AppStrings strings;
  final QuickSettings settings;
  final PerfMenuState perf;
  final ConnectivityStatus radios;

  static String percent(double? v) => '${((v ?? 0) * 100).round()} %';

  String text(QuickRow row) {
    final tdp = settings.tdp;
    final gpu = settings.gpuClock;
    final display = perf.display;
    return switch (row) {
      QuickRow.brightness => percent(settings.brightness),
      QuickRow.volume => percent(settings.volume),
      QuickRow.fpsLimit =>
        (display.fpsLimit ?? 0) == 0
            ? strings.text('No limit')
            : '${display.fpsLimit}',
      QuickRow.scalingFilter => strings.text(
        quickFilterLabels[display.scalingFilter] ?? '',
      ),
      QuickRow.overlay =>
        perf.overlay == null
            ? '—'
            : strings.text(quickStatsLabels[perf.overlay]!),
      QuickRow.tdp => tdp == null ? strings.text('Auto') : '${tdp.current} W',
      QuickRow.gpuClock =>
        gpu?.manual ?? false
            ? '${gpu!.current} MHz'
            : strings.text('Automatic'),
      QuickRow.sharpness => '${display.sharpness ?? 0}',
      QuickRow.wifi ||
      QuickRow.bluetooth ||
      QuickRow.airplane ||
      QuickRow.performance ||
      QuickRow.advanced => '',
    };
  }

  static double _fraction(int value, int min, int max) =>
      max == min ? 0 : (value - min) / (max - min);

  /// Null for the rows without a slider.
  double? fraction(QuickRow row) {
    final tdp = settings.tdp;
    final gpu = settings.gpuClock;
    return switch (row) {
      QuickRow.brightness => settings.brightness,
      QuickRow.volume => settings.volume,
      QuickRow.tdp =>
        tdp == null ? 0 : _fraction(tdp.current, tdp.min, tdp.max),
      QuickRow.gpuClock =>
        gpu == null || !gpu.manual
            ? 0
            : _fraction(gpu.current, gpu.min, gpu.max),
      QuickRow.sharpness =>
        (perf.display.sharpness ?? 0) / DisplayPerfPort.maxSharpness,
      _ => null,
    };
  }

  String? detail(QuickRow row) {
    final blocked = rowBlockedReason(row, settings, perf);
    if (blocked != null) return strings.text(blocked);
    if (row == QuickRow.tdp && settings.tdp == null) {
      return strings.text('Adjusting switches to the custom mode');
    }
    return null;
  }
}

/// Keeps the focused widget inside the scrolling body (large interface only).
void _reveal(BuildContext context) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(context, alignmentPolicy: policy);
    }
  });
}

class _Row extends ConsumerWidget {
  const _Row({required this.row, required this.values, required this.open});

  final QuickRow row;
  final _Values values;

  /// Advanced settings expanded.
  final bool open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    if (highlighted) _reveal(context);
    final style = context.style;
    final modal = style.modal;
    final strings = values.strings;
    final blocked = rowBlockedReason(row, values.settings, values.perf) != null;
    final color = blocked
        ? style.colors.onSurfaceDisabled
        : style.colors.onSurface;
    final label = Text(
      strings.text(_labels[row]!),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.text.menuItem.copyWith(color: color),
    );
    final icon = Icon(_icons[row], color: color, size: modal.itemIconSize);
    final fraction = values.fraction(row);
    final detail = values.detail(row);

    final trailing = switch (row) {
      QuickRow.performance => const SizedBox.shrink(),
      QuickRow.advanced => Icon(
        open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
        color: highlighted ? style.colors.accent : style.colors.muted,
        size: modal.itemIconSize,
      ),
      QuickRow.fpsLimit ||
      QuickRow.scalingFilter ||
      QuickRow.overlay => _Picker(
        value: values.text(row),
        color: color,
        highlighted: highlighted && !blocked,
      ),
      _ => Text(
        values.text(row),
        style: style.text.quickValue.copyWith(color: color),
      ),
    };

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: row == QuickRow.performance
              ? modal.segmentHeight + modal.segmentTrackPadding.vertical
              : modal.quickLineHeight,
          child: Row(
            children: [
              icon,
              SizedBox(width: modal.itemIconGap),
              if (row == QuickRow.performance) ...[
                SizedBox(width: modal.modeLabelWidth, child: label),
                Expanded(child: _Segments(settings: values.settings)),
              ] else ...[
                Expanded(child: label),
                trailing,
              ],
            ],
          ),
        ),
        if (fraction != null) ...[
          SizedBox(height: modal.sliderGap),
          ClipRRect(
            borderRadius: style.radii.borderSmall,
            child: LinearProgressIndicator(
              value: fraction.clamp(0.0, 1.0),
              minHeight: modal.sliderHeight,
              color: style.colors.accent,
              backgroundColor: style.colors.divider,
            ),
          ),
        ],
        if (detail != null) Text(detail, style: style.text.itemDetail),
      ],
    );

    final item = Padding(
      padding: modal.quickRowMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          padding: modal.quickRowPadding,
          decoration: style.surfaces.menuRow(focused: highlighted),
          child: content,
        ),
      ),
    );
    // Touch: a first tap selects the row; on the selected row the left half
    // is ← and the right half →, like the D-pad on the value.
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return item;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        if (!highlighted) {
          onTouch(TouchItem(TouchArea.choice, row));
          if (row == QuickRow.advanced) onTouch(const TouchKey(NavKey.a));
          return;
        }
        if (row == QuickRow.advanced) {
          onTouch(const TouchKey(NavKey.a));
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

/// `‹ value ›`, the chevrons in the accent while focused.
class _Picker extends StatelessWidget {
  const _Picker({
    required this.value,
    required this.color,
    required this.highlighted,
  });

  final String value;
  final Color color;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    Widget chevron(IconData icon) => Icon(
      icon,
      color: highlighted ? style.colors.accent : style.colors.muted,
      size: modal.itemIconSize,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chevron(Icons.chevron_left_rounded),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: modal.pickerValueWidth),
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: style.text.quickValue.copyWith(color: color),
          ),
        ),
        chevron(Icons.chevron_right_rounded),
      ],
    );
  }
}

/// The modes the machine reports, the current one filled.
class _Segments extends StatelessWidget {
  const _Segments({required this.settings});

  final QuickSettings settings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    return Container(
      padding: modal.segmentTrackPadding,
      decoration: style.surfaces.segmentTrack,
      child: Row(
        children: [
          for (final id in settings.profiles)
            Expanded(
              child: Touchable(
                target: TouchItem(TouchArea.choice, QuickSegment(id)),
                child: AnimatedContainer(
                  duration: modal.animation,
                  height: modal.segmentHeight,
                  alignment: Alignment.center,
                  decoration: style.surfaces.segment(
                    selected: id == settings.profile,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      quickModeLabel(strings, id),
                      style: style.text.chipLabel.copyWith(
                        color: id == settings.profile
                            ? style.colors.onAccent
                            : style.colors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The radios as toggle tiles on one line.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.rows, required this.radios});

  final List<QuickRow> rows;
  final ConnectivityStatus radios;

  @override
  Widget build(BuildContext context) {
    final modal = context.style.modal;
    final margin = modal.quickRowMargin;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin.left,
        modal.itemInset,
        margin.right,
        margin.bottom,
      ),
      child: Row(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) SizedBox(width: modal.tileGap),
            Expanded(
              child: _Tile(
                row: row,
                on:
                    switch (row) {
                      QuickRow.wifi => radios.wifi,
                      QuickRow.bluetooth => radios.bluetooth,
                      _ => radios.airplane,
                    } ??
                    false,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({required this.row, required this.on});

  final QuickRow row;
  final bool on;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    if (highlighted) _reveal(context);
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final tile = FocusFrame(
      active: highlighted,
      radius: style.radii.small,
      child: AnimatedContainer(
        duration: modal.animation,
        height: modal.tileHeight,
        decoration: style.surfaces.quickTile(on: on),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _icons[row],
              color: on ? style.colors.accent : style.colors.muted,
              size: modal.itemIconSize,
            ),
            SizedBox(height: modal.tileLabelGap),
            Text(
              strings.text(_labels[row]!),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.chipLabel.copyWith(
                color: on ? style.colors.onSurface : style.colors.muted,
              ),
            ),
          ],
        ),
      ),
    );
    final onTouch = TouchInput.maybeOf(context);
    return Semantics(
      toggled: on,
      child: onTouch == null
          ? tile
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!highlighted) onTouch(TouchItem(TouchArea.choice, row));
                onTouch(const TouchKey(NavKey.a));
              },
              child: tile,
            ),
    );
  }
}

/// "PREY · GAME PROFILE [Modified]", or "DEFAULT PROFILE" from the home.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.perf});

  final PerfMenuState perf;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final title = perf.hasGame
        ? '${perf.appTitle ?? ''} · ${strings.text('Game profile')}'
        : strings.text('Default profile');
    return Padding(
      padding: modal.sectionPadding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.sectionLabel,
            ),
          ),
          if (perf.hasOverride)
            Container(
              padding: modal.chipPadding,
              decoration: style.surfaces.accentChip,
              child: Text(
                strings.text('Modified'),
                style: style.text.chipLabel.copyWith(
                  color: style.colors.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The upper block folded to one line; a tap goes back to it.
class _Summary extends StatelessWidget {
  const _Summary({required this.settings, required this.radios});

  final QuickSettings settings;
  final ConnectivityStatus radios;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    Widget icon(IconData data, {bool on = false}) => Icon(
      data,
      color: on ? style.colors.accent : style.colors.muted,
      size: modal.summaryIconSize,
    );
    Widget level(IconData data, double value) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon(data),
        SizedBox(width: modal.tileLabelGap),
        Text(_Values.percent(value), style: style.text.bodyMuted),
      ],
    );
    final children = [
      if (settings.brightness case final v?)
        level(_icons[QuickRow.brightness]!, v),
      if (settings.volume case final v?) level(_icons[QuickRow.volume]!, v),
      if (radios.wifi case final on?) icon(_icons[QuickRow.wifi]!, on: on),
      if (radios.bluetooth case final on?)
        icon(_icons[QuickRow.bluetooth]!, on: on),
      if (radios.airplane ?? false) icon(_icons[QuickRow.airplane]!, on: true),
    ];
    return Touchable(
      target: TouchItem(
        TouchArea.choice,
        settings.brightness != null ? QuickRow.brightness : QuickRow.volume,
      ),
      child: Padding(
        padding: modal.summaryPadding,
        child: Row(
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0) SizedBox(width: modal.summaryGap),
              child,
            ],
          ],
        ),
      ),
    );
  }
}
