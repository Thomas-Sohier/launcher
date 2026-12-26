// What each line of the quick menu shows: icons, labels and the value of a
// row, derived so that a row only rebuilds when its own content changes.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show IconData, Icons;
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';

export 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart'
    show quickIcons, quickRowHelp, quickRowLabels;

IconData quickIcon(QuickItem item) => switch (item) {
  final QuickRow row => quickIcons[row]!,
  QuickPin(:final option) => option.icon,
  QuickSectionToggle.mako => Icons.animation_rounded,
  QuickSectionToggle.optiscaler => Icons.high_quality_rounded,
  QuickSectionToggle() => Icons.tune_rounded,
};

String quickLabel(QuickItem item) => switch (item) {
  final QuickRow row => quickRowLabels[row]!,
  QuickPin(:final option) => option.label,
  QuickSectionToggle.mako => 'MAKO',
  QuickSectionToggle.optiscaler => 'OptiScaler',
  QuickSectionToggle() => 'Expert settings',
};

/// Whether an [EnhancementOption] is a pure binary on/off switch.
bool isQuickToggleOption(EnhancementOption option) =>
    option.choices.length == 2 &&
    option.choices[0].id == 'off' &&
    option.choices[1].id == 'on';

/// Whether [item] should be presented and toggled as a binary on/off switch.
bool isQuickToggleItem(QuickItem item) => switch (item) {
  QuickRow.cpuBoost || QuickRow.smt => true,
  QuickPin(:final option) => isQuickToggleOption(option),
  _ => false,
};

String quickPercent(double? v) => '${((v ?? 0) * 100).round()} %';

/// The content of one row; [fraction] is non-null for full-height slider bars,
/// and [toggle] is non-null for binary switch rows.
typedef QuickRowView = ({
  String text,
  double? fraction,
  bool? toggle,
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
        case QuickSectionToggle():
          return (
            text: '',
            fraction: null,
            toggle: null,
            detail: null,
            blocked: false,
          );
        case final QuickRow own:
          row = own;
      }
      final perf = ref.watch(perfMenuProvider);
      final appId = perf.appId;
      final effectiveGyro = ref.watch(
        controllerProfilesProvider.select((p) => p.gyroFor(appId)),
      );
      final values = _Values(
        strings,
        ref.watch(quickSettingsProvider),
        perf,
        ref.watch(audioRoutesProvider),
        ref.watch(eppStateProvider),
        effectiveGyro,
        ref.watch(wireGuardProvider),
      );
      return (
        text: values.text(row),
        fraction: values.fraction(row),
        toggle: values.toggle(row),
        detail: values.detail(row),
        blocked: rowBlockedReason(row, values.settings, values.perf) != null,
      );
    });

double? _pinFraction(EnhancementOption option, String value) {
  if (option.key != 'optiscaler_sharpness') return null;
  if (value == 'auto' || value == 'off') return 0;
  return (double.tryParse(value) ?? 0).clamp(0.0, 1.0);
}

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
    fraction: _pinFraction(option, value),
    toggle: isQuickToggleOption(option) ? value == 'on' : null,
    detail: obstacle != null
        ? strings.text(obstacle)
        : follows
        ? null
        : strings.text('Applies the next time it starts'),
    blocked: obstacle != null,
  );
}

class _Values {
  const _Values(
    this.strings,
    this.settings,
    this.perf,
    this.audioRoutes,
    this.epp,
    this.gyro,
    this.wireGuard,
  );

  final AppStrings strings;
  final QuickSettings settings;
  final PerfMenuState perf;
  final List<AudioRoute> audioRoutes;
  final EppState epp;
  final GyroConfig gyro;
  final WireGuardState wireGuard;

  String text(QuickRow row) {
    final tdp = settings.tdp;
    final gpu = settings.gpuClock;
    final cores = settings.cpuCores;
    final display = perf.display;
    return switch (row) {
      QuickRow.brightness => quickPercent(settings.brightness),
      QuickRow.volume =>
        settings.volumeMuted
            ? strings.text('Muted')
            : quickPercent(settings.volume),
      QuickRow.audioOutput =>
        audioRoutes.where((r) => r.isDefault).firstOrNull?.name ??
            audioRoutes.firstOrNull?.name ??
            '—',
      QuickRow.wireGuard =>
        wireGuard.tunnels.where((t) => t.isUp).firstOrNull?.name ??
            strings.text('Turned off'),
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
      QuickRow.cpuBoost => strings.text(
        (settings.cpuBoost ?? false) ? 'On' : 'Off',
      ),
      QuickRow.smt => strings.text(
        (settings.smtEnabled ?? false) ? 'On' : 'Off',
      ),
      QuickRow.cpuCores =>
        cores == null ? '—' : '${cores.current} / ${cores.max}',
      QuickRow.epp =>
        epp.current == null ? '—' : eppPreferenceLabel(strings, epp.current!),
      QuickRow.sharpness => '${display.sharpness ?? 0}',
      QuickRow.gyroMode => gyroModeLabel(strings, gyro.mode),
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

  /// Non-null for binary on/off rows rendered with a toggle switch.
  bool? toggle(QuickRow row) => switch (row) {
    QuickRow.cpuBoost => settings.cpuBoost ?? false,
    QuickRow.smt => settings.smtEnabled ?? false,
    _ => null,
  };

  /// Null for the rows without a slider.
  double? fraction(QuickRow row) {
    final tdp = settings.tdp;
    final gpu = settings.gpuClock;
    final cores = settings.cpuCores;
    return switch (row) {
      QuickRow.brightness => settings.brightness,
      QuickRow.volume => settings.volumeMuted ? 0.0 : settings.volume,
      QuickRow.tdp =>
        tdp == null ? 0 : _fraction(tdp.current, tdp.min, tdp.max),
      QuickRow.gpuClock =>
        gpu == null || !gpu.manual
            ? 0
            : _fraction(gpu.current, gpu.min, gpu.max),
      QuickRow.cpuCores =>
        cores == null ? 0 : _fraction(cores.current, cores.min, cores.max),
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
