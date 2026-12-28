// What each line of the quick menu shows: icons, labels and the value of a
// row, derived so that a row only rebuilds when its own content changes.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart' show IconData;
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/features/audio/models/audio_route_label.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/energy/models/game_tuning.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_loaded.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_settings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_energy.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';

export 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart'
    show quickIcons, quickRowHelp, quickRowLabels;

IconData quickIcon(QuickItem item) => switch (item) {
  final QuickRow row => quickIcons[row]!,
  QuickPin(:final option) => option.icon,
  QuickSectionToggle.mako => LucideIcons.waves,
  QuickSectionToggle.optiscaler => LucideIcons.badgeCheck,
  QuickSectionToggle() => LucideIcons.slidersHorizontal,
};

String quickLabel(QuickItem item) => switch (item) {
  final QuickRow row => quickRowLabels[row]!,
  QuickPin(:final option) => quickPinLabels[option.key] ?? option.label,
  QuickSectionToggle.mako => 'MAKO',
  QuickSectionToggle.optiscaler => 'OptiScaler',
  QuickSectionToggle() => 'Expert settings',
};

/// Shorter names than in the Settings, where nothing says which engine the
/// option belongs to.
const quickPinLabels = <String, String>{
  'mako': 'Enable MAKO',
  'optiscaler_upscaler': 'Upscaling engine',
  'optiscaler_ratio': 'Quality ratio',
};

/// [choice] of [option], short enough for a segment.
String quickChoiceLabel(
  AppStrings strings,
  EnhancementOption option,
  EnhancementChoice choice,
) => switch (choice.id) {
  'auto' => strings.text('Auto'),
  'fsr31_12' => 'FSR DX12',
  final ratio when option.key == 'optiscaler_ratio' =>
    '${strings.isFrench ? ratio.replaceAll('.', ',') : ratio}×',
  _ => strings.text(choice.label),
};

/// MangoHud levels, as segments.
String quickStatsLabel(AppStrings strings, PerfOverlayLevel level) =>
    switch (level) {
      PerfOverlayLevel.off => strings.text('HUD hidden'),
      PerfOverlayLevel.fps => strings.frameUnit,
      PerfOverlayLevel.compact => strings.text('Compact'),
      PerfOverlayLevel.detail => strings.text('Full stats'),
    };

String quickFilterLabel(AppStrings strings, ScalingFilter filter) =>
    switch (filter) {
      ScalingFilter.linear => strings.text('Linear'),
      ScalingFilter.nearest => strings.text('Sharp'),
      ScalingFilter.fsr => 'FSR',
      ScalingFilter.nis => 'NIS',
      ScalingFilter.pixel => strings.text('Pixel'),
    };

/// `60 FPS`, or `Unlimited`; `48 FPS · 144 Hz` with the rate it costs ([hz],
/// see [costlyRefreshRate]).
String quickFps(AppStrings strings, int fps, {int? hz}) => [
  if (fps == 0) strings.text('Unlimited') else '$fps ${strings.frameUnit}',
  if (hz != null) '$hz Hz',
].join(' · ');

String quickPercent(double? v) => '${((v ?? 0) * 100).round()} %';

/// The content of one row; [fraction] is non-null for sliders, [toggle] for
/// on/off switches. [reason] says why the row does nothing (dimmed), [detail]
/// something else worth knowing.
typedef QuickRowView = ({
  String text,
  double? fraction,
  bool? toggle,
  String? detail,
  String? reason,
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
            reason: null,
          );
        case final QuickRow own:
          row = own;
      }
      final machine = ref.watch(quickMachineProvider);
      final blocked = machine.blockedReason(row);
      final values = _Values(
        strings,
        machine,
        ref.watch(
          controllerProfilesProvider.select(
            (p) => p.gyroFor(machine.perf.targetAppId),
          ),
        ),
      );
      return (
        text: switch (row) {
          QuickRow.optimize => switch (ref.watch(gameTunerProvider)) {
            TuningRunning(:final watts?) => strings.tuningTrying(watts),
            TuningRunning() => strings.text('Reading…'),
            _ => '',
          },
          _ => values.text(row),
        },
        fraction: values.fraction(row),
        toggle: values.toggle(row),
        detail: switch (row) {
          QuickRow.tdp when machine.settings.tdp == null => strings.text(
            'Adjusting switches to the custom mode',
          ),
          QuickRow.tdp => ref.watch(quickForecastProvider(strings)),
          QuickRow.optimize => switch (ref.watch(gameTunerProvider)) {
            TuningRunning() => strings.text('A: stop'),
            TuningDone(:final gameId, :final watts)
                when gameId == machine.perf.appId =>
              strings.tuningKept(watts),
            _ => strings.text('Finds the lowest power that keeps the pace'),
          },
          QuickRow.audioOutput => switch (machine.audioRoute) {
            null => null,
            final route => audioRouteDetail(route),
          },
          _ => null,
        },
        // Nothing is known before the first read: no reason to give yet.
        reason: blocked == null
            ? null
            : strings.text(
                machine.available(row) || ref.watch(quickValuesReadProvider)
                    ? blocked
                    : 'Reading…',
              ),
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
          ref.watch(enhancementLoadedProvider((enhancementOf(option), appId)));
  return (
    text: quickChoiceLabel(strings, option, option.choice(value)),
    fraction: quickPinFraction(option, value),
    toggle: isQuickToggleOption(option) ? value == 'on' : null,
    detail: follows ? null : strings.text('Applies the next time it starts'),
    reason: obstacle == null ? null : strings.text(obstacle),
  );
}

class _Values {
  const _Values(this.strings, this.machine, this.gyro);

  static const _none = '—';

  final AppStrings strings;
  final QuickMachine machine;
  final GyroConfig gyro;

  String text(QuickRow row) {
    final settings = machine.settings;
    final perf = machine.perf;
    final display = perf.display;
    return switch (row) {
      QuickRow.brightness => switch (settings.brightness) {
        null => _none,
        final v => quickPercent(v),
      },
      QuickRow.volume => switch (settings.volume) {
        null => _none,
        _ when settings.volumeMuted => strings.text('Muted'),
        final v => quickPercent(v),
      },
      QuickRow.audioOutput => switch (machine.audioRoute) {
        null => _none,
        final route => audioRouteLabel(route, strings),
      },
      QuickRow.fpsLimit => switch (display.fpsLimit) {
        null => _none,
        final fps => quickFps(
          strings,
          fps,
          hz: costlyRefreshRate(display.refreshRate, display.screenRates),
        ),
      },
      QuickRow.refreshRate => switch (display.refreshRate) {
        null => _none,
        0 => strings.text('Dynamic'),
        final hz => '$hz Hz',
      },
      QuickRow.tdp => switch (settings.tdp) {
        null when !machine.available(row) => _none,
        null => strings.text('Auto'),
        final tdp => '${tdp.current} W',
      },
      QuickRow.gpuClock => switch (settings.gpuClock) {
        null => _none,
        final gpu => '${gpu.current} MHz',
      },
      QuickRow.cpuCores => switch (settings.cpuCores) {
        null => _none,
        final cores => '${cores.current} / ${cores.max}',
      },
      QuickRow.epp => switch (machine.epp.current) {
        null => _none,
        final epp => eppPreferenceLabel(strings, epp),
      },
      QuickRow.sharpness =>
        '${display.sharpness ?? 0} / ${DisplayPerfPort.maxSharpness}',
      QuickRow.gyroMode => gyroModeLabel(strings, gyro.mode),
      _ => '',
    };
  }

  static double _fraction(int value, int min, int max) =>
      max == min ? 0 : (value - min) / (max - min);

  /// Non-null for the rows drawn as an on/off switch.
  bool? toggle(QuickRow row) => switch (row) {
    QuickRow.gpuManual => machine.settings.gpuClock?.manual ?? false,
    QuickRow.cpuBoost => machine.settings.cpuBoost ?? false,
    QuickRow.smt => machine.settings.smtEnabled ?? false,
    QuickRow.halfRateShading => machine.perf.display.vrs == VrsMode.x2,
    QuickRow.hdr => switch (machine.toggles.hdr) {
      ToggleReady(:final on) => on,
      _ => false,
    },
    _ => null,
  };

  /// Null for the rows without a slider.
  double? fraction(QuickRow row) {
    final settings = machine.settings;
    return switch (row) {
      QuickRow.brightness => settings.brightness ?? 0,
      QuickRow.volume => settings.volumeMuted ? 0.0 : settings.volume ?? 0,
      QuickRow.tdp => switch (settings.tdp) {
        null => 0,
        final tdp => _fraction(tdp.current, tdp.min, tdp.max),
      },
      QuickRow.gpuClock => switch (settings.gpuClock) {
        null => 0,
        final gpu => _fraction(gpu.current, gpu.min, gpu.effectiveMax),
      },
      QuickRow.cpuCores => switch (settings.cpuCores) {
        null => 0,
        final cores => _fraction(cores.current, cores.min, cores.max),
      },
      QuickRow.sharpness =>
        (machine.perf.display.sharpness ?? 0) / DisplayPerfPort.maxSharpness,
      _ => null,
    };
  }
}
