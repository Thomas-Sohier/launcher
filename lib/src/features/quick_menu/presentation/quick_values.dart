// What each line of the quick menu shows: icons, labels and the value of a
// row, derived so that a row only rebuilds when its own content changes.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';

const quickIcons = <QuickRow, IconData>{
  QuickRow.brightness: Icons.light_mode_rounded,
  QuickRow.volume: Icons.volume_up_rounded,
  QuickRow.wifi: Icons.wifi_rounded,
  QuickRow.bluetooth: Icons.bluetooth_rounded,
  QuickRow.airplane: Icons.airplanemode_active_rounded,
  QuickRow.touchpad: Icons.touch_app_rounded,
  QuickRow.gyroscope: Icons.screen_rotation_rounded,
  QuickRow.performance: Icons.speed_rounded,
  QuickRow.fpsLimit: Icons.timer_rounded,
  QuickRow.scalingFilter: Icons.aspect_ratio_rounded,
  QuickRow.overlay: Icons.monitor_heart_rounded,
  QuickRow.advanced: Icons.tune_rounded,
  QuickRow.tdp: Icons.bolt_rounded,
  QuickRow.gpuClock: Icons.developer_board_rounded,
  QuickRow.sharpness: Icons.deblur_rounded,
};

const quickRowLabels = <QuickRow, String>{
  QuickRow.brightness: 'Brightness',
  QuickRow.volume: 'Volume',
  QuickRow.wifi: 'Wi-Fi',
  QuickRow.bluetooth: 'Bluetooth',
  QuickRow.airplane: 'Airplane',
  QuickRow.touchpad: 'Touchpad',
  QuickRow.gyroscope: 'Gyroscope',
  QuickRow.performance: 'Mode',
  QuickRow.fpsLimit: 'Frame rate',
  QuickRow.scalingFilter: 'Image',
  QuickRow.overlay: 'Stats',
  QuickRow.advanced: 'Advanced',
  QuickRow.tdp: 'Power (TDP)',
  QuickRow.gpuClock: 'GPU clock',
  QuickRow.sharpness: 'Sharpness',
};

IconData quickIcon(QuickItem item) => switch (item) {
  final QuickRow row => quickIcons[row]!,
  QuickPin(:final option) => option.icon,
};

String quickLabel(QuickItem item) => switch (item) {
  final QuickRow row => quickRowLabels[row]!,
  QuickPin(:final option) => option.label,
};

String quickPercent(double? v) => '${((v ?? 0) * 100).round()} %';

/// The content of one row; [fraction] is null for the rows without a slider.
typedef QuickRowView = ({
  String text,
  double? fraction,
  String? detail,
  bool blocked,
});

final quickRowViewProvider = Provider.autoDispose
    .family<QuickRowView, (QuickItem, AppStrings)>((ref, key) {
      final (item, strings) = key;
      final QuickRow row;
      switch (item) {
        case QuickPin(:final option):
          return _pinView(ref, option, strings);
        case final QuickRow own:
          row = own;
      }
      final values = _Values(
        strings,
        ref.watch(quickSettingsProvider),
        ref.watch(perfMenuProvider),
      );
      return (
        text: values.text(row),
        fraction: values.fraction(row),
        detail: values.detail(row),
        blocked: rowBlockedReason(row, values.settings, values.perf) != null,
      );
    });

QuickRowView _pinView(Ref ref, EnhancementOption option, AppStrings strings) {
  final value = ref.watch(quickEnhancementsProvider.select((v) => v[option]));
  final obstacle = ref
      .watch(quickPinObstacleProvider(option))
      .unwrapPrevious()
      .value;
  final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
  final follows =
      appId == null ||
      option.live &&
          ref
              .read(enhancementSessionProvider)
              .isLoaded(enhancementOf(option), appId);
  return (
    text: strings.text(option.choice(value).label),
    fraction: null,
    detail: obstacle != null
        ? strings.text(obstacle)
        : follows
        ? null
        : strings.text('Applies the next time it starts'),
    blocked: obstacle != null,
  );
}

class _Values {
  const _Values(this.strings, this.settings, this.perf);

  final AppStrings strings;
  final QuickSettings settings;
  final PerfMenuState perf;

  String text(QuickRow row) {
    final tdp = settings.tdp;
    final gpu = settings.gpuClock;
    final display = perf.display;
    return switch (row) {
      QuickRow.brightness => quickPercent(settings.brightness),
      QuickRow.volume => quickPercent(settings.volume),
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
      QuickRow.touchpad ||
      QuickRow.gyroscope ||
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
