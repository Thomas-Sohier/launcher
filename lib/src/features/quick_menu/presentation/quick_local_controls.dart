// Session-synced Quick Menu controls backed by [quickUiPrefsProvider] for
// options without a live Linux backend port yet, plus the live WireGuard row
// that pairs tunnel status with the active network address.
//
// Zero hardcoded colors, font sizes, decorations, radii or animation durations:
// every visual token comes from `context.style` and `context.motion` via the
// shared `launcher_ui` console controls.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_ui_prefs_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

String _networkAddress(NetworkStatus status) => switch (status) {
  NetworkWired(:final address) ||
  NetworkWireless(:final address) => address ?? '',
  NetworkOffline() || NetworkUnknown() => '',
};

String _wireGuardSubtitle({
  required AppStrings strings,
  required bool airplane,
  required WireGuardTunnel? activeTunnel,
  required WireGuardTunnel? displayTunnel,
  required String address,
}) {
  if (airplane) return strings.text('Turned off');
  if (activeTunnel != null) {
    if (activeTunnel.link == ConnectionLink.connecting) {
      return '${activeTunnel.name} · ${strings.text('Connecting…')}';
    }
    if (address.isNotEmpty) {
      return '${activeTunnel.name} · $address';
    }
    final link = strings.connectionLink(activeTunnel.link);
    return link == null ? activeTunnel.name : '${activeTunnel.name} · $link';
  }
  if (displayTunnel != null) {
    return '${displayTunnel.name} · ${strings.text('Turned off')}';
  }
  return strings.text('Turned off');
}

/// Fallback audio output stepper (`Haut-parleurs`, `Casque USB-C`, `HDMI / Dock`),
/// synced with [quickUiPrefsProvider].
class LocalAudioOutputStepper extends ConsumerWidget {
  const LocalAudioOutputStepper({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioOutput = ref.watch(
      quickUiPrefsProvider.select((p) => p.audioOutput),
    );
    final strings = context.launcher.strings;
    final label = switch (audioOutput) {
      'usb_headset' ||
      'headphones' => strings.isFrench ? 'Casque USB-C' : 'USB-C headset',
      'hdmi' => 'HDMI / Dock',
      _ => strings.isFrench ? 'Haut-parleurs' : 'Speakers',
    };
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleStepperRow(
        label: strings.text('Audio output'),
        valueText: label,
        onPrev: () =>
            ref.read(quickUiPrefsProvider.notifier).cycleAudioOutput(-1),
        onNext: () =>
            ref.read(quickUiPrefsProvider.notifier).cycleAudioOutput(1),
      ),
    );
  }
}

/// Live WireGuard row backed by [wireGuardProvider] and [networkStatusProvider],
/// gracefully showing tunnel status and address when present.
class QuickWireGuardRow extends ConsumerWidget {
  const QuickWireGuardRow({super.key, required this.layout});

  final Object layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == QuickRow.wireGuard),
    );
    final airplane =
        ref.watch(connectivityProvider.select((r) => r.airplane)) ?? false;
    final wg = ref.watch(wireGuardProvider);
    final address = ref.watch(networkStatusProvider.select(_networkAddress));
    final strings = context.launcher.strings;
    final onTouch = TouchInput.maybeOf(context);

    final activeTunnel = wg.tunnels.where((t) => t.isUp).firstOrNull;
    final isActive = !airplane && activeTunnel != null;
    final isConnecting =
        isActive && activeTunnel.link == ConnectionLink.connecting;
    final displayTunnel = activeTunnel ?? wg.tunnels.firstOrNull;
    final tunnelLabel = isActive ? activeTunnel.name : strings.text('Off');
    final statusLabel = airplane
        ? strings.text('Cut')
        : isConnecting
        ? strings.text('Connecting…')
        : isActive
        ? strings.text('Active')
        : strings.text('Inactive');
    final subtitle = _wireGuardSubtitle(
      strings: strings,
      airplane: airplane,
      activeTunnel: activeTunnel,
      displayTunnel: displayTunnel,
      address: address,
    );

    VoidCallback? selectOrStep(NavKey key) {
      if (onTouch == null) return null;
      return () {
        if (!highlighted) {
          onTouch(const TouchItem(TouchArea.choice, QuickRow.wireGuard));
          return;
        }
        onTouch(TouchKey(key));
      };
    }

    final row = Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleWireGuardRow(
        icon: isActive
            ? Icons.verified_user_rounded
            : quickIcons[QuickRow.wireGuard]!,
        title: strings.text(quickRowLabels[QuickRow.wireGuard]!),
        statusLabel: statusLabel,
        subtitle: subtitle,
        tunnelLabel: tunnelLabel,
        active: isActive,
        disabled: airplane,
        focused: highlighted,
        onTap: selectOrStep(NavKey.right),
        onPrev: selectOrStep(NavKey.left),
        onNext: selectOrStep(NavKey.right),
      ),
    );

    return QuickReveal(
      active: highlighted,
      layout: (QuickRow.wireGuard, layout),
      child: row,
    );
  }
}

/// Fallback WireGuard row when no real tunnel is configured yet. Still reflects
/// live tunnel status/address gracefully if [wireGuardProvider] exposes one.
class LocalWireGuardRow extends ConsumerWidget {
  const LocalWireGuardRow({super.key, this.airplane = false});

  final bool airplane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wg = ref.watch(wireGuardProvider);
    final address = ref.watch(networkStatusProvider.select(_networkAddress));
    final strings = context.launcher.strings;
    final activeTunnel = wg.tunnels.where((t) => t.isUp).firstOrNull;
    final isActive = !airplane && activeTunnel != null;
    final isConnecting =
        isActive && activeTunnel.link == ConnectionLink.connecting;
    final displayTunnel = activeTunnel ?? wg.tunnels.firstOrNull;
    final statusLabel = airplane
        ? strings.text('Cut')
        : isConnecting
        ? strings.text('Connecting…')
        : isActive
        ? strings.text('Active')
        : strings.text('Inactive');
    final subtitle = _wireGuardSubtitle(
      strings: strings,
      airplane: airplane,
      activeTunnel: activeTunnel,
      displayTunnel: displayTunnel,
      address: address,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleWireGuardRow(
        icon: isActive ? Icons.verified_user_rounded : Icons.vpn_key_rounded,
        title: strings.text('WireGuard'),
        statusLabel: statusLabel,
        subtitle: subtitle,
        tunnelLabel: isActive ? activeTunnel.name : strings.text('Off'),
        active: isActive,
        disabled: airplane,
      ),
    );
  }
}

/// Session-synced toggle tile for comfort/sensor options without a backend yet
/// (`Mode nuit`, `Microphone`, or fallback `Pavé tactile` / `Gyroscope`).
class LocalComfortTile extends ConsumerWidget {
  const LocalComfortTile({
    super.key,
    required this.icon,
    required this.offIcon,
    required this.label,
    required this.select,
    required this.onToggle,
    this.offStatusLabel,
  });

  final IconData icon;
  final IconData offIcon;
  final String label;
  final bool Function(QuickUiPrefs) select;
  final void Function(QuickUiPrefsNotifier) onToggle;
  final String? offStatusLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(quickUiPrefsProvider.select(select));
    final strings = context.launcher.strings;
    return ConsoleQuickTile(
      icon: active ? icon : offIcon,
      label: label,
      statusLabel: active
          ? strings.text('Active')
          : (offStatusLabel ?? strings.text('Inactive')),
      active: active,
      onTap: () => onToggle(ref.read(quickUiPrefsProvider.notifier)),
    );
  }
}

/// Session-synced toggle row (`HDR`, `Ombrage demi-taux`, fallback toggles).
class LocalToggleRow extends ConsumerWidget {
  const LocalToggleRow({
    super.key,
    required this.label,
    required this.select,
    required this.onToggle,
  });

  final String label;
  final bool Function(QuickUiPrefs) select;
  final void Function(QuickUiPrefsNotifier) onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(quickUiPrefsProvider.select(select));
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleToggleRow(
        label: label,
        checked: value,
        onTap: () => onToggle(ref.read(quickUiPrefsProvider.notifier)),
      ),
    );
  }
}

/// Session-synced FSR sharpness slider (`0..5`) shown directly under
/// `Filtre d'image` when [ScalingFilter.fsr] is active without a live sharpness
/// backend atom.
class LocalFsrSharpnessSlider extends ConsumerWidget {
  const LocalFsrSharpnessSlider({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sharpness = ref.watch(
      quickUiPrefsProvider.select((p) => p.fsrSharpness),
    );
    final strings = context.launcher.strings;
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleSliderCard(
        label: strings.isFrench ? 'Netteté FSR' : 'FSR sharpness',
        value: sharpness.toDouble(),
        max: 5,
        displayValue: '$sharpness / 5',
        onChanged: (next) => ref
            .read(quickUiPrefsProvider.notifier)
            .setFsrSharpness(next.round()),
      ),
    );
  }
}

/// Session-synced Gamescope image filter + conditional FSR sharpness controls
/// used when the machine does not expose a live `ScalingFilter` port.
class LocalGamescopeFilterControls extends ConsumerWidget {
  const LocalGamescopeFilterControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(
      quickUiPrefsProvider.select((p) => p.scalingFilter),
    );
    final strings = context.launcher.strings;
    final gap = context.style.surfaces.consoleRowGap;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: ConsoleSegmentedControl<ScalingFilter>(
            label: strings.isFrench ? 'Filtre d’image' : 'Image filter',
            options: [
              ConsoleSegmentedOption(
                value: ScalingFilter.nearest,
                label: strings.isFrench ? 'Aucun' : 'None',
              ),
              ConsoleSegmentedOption(
                value: ScalingFilter.linear,
                label: strings.isFrench ? 'Linéaire' : 'Linear',
              ),
              ConsoleSegmentedOption(
                value: ScalingFilter.pixel,
                label: strings.isFrench ? 'Entier' : 'Integer',
              ),
              const ConsoleSegmentedOption(
                value: ScalingFilter.fsr,
                label: 'FSR',
              ),
            ],
            value: filter,
            onChanged: (next) =>
                ref.read(quickUiPrefsProvider.notifier).setScalingFilter(next),
          ),
        ),
        if (filter == ScalingFilter.fsr) const LocalFsrSharpnessSlider(),
      ],
    );
  }
}

/// Session-synced MangoHud stats segmented control fallback.
class LocalOverlaySegments extends ConsumerWidget {
  const LocalOverlaySegments({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = ref.watch(quickUiPrefsProvider.select((p) => p.overlayLevel));
    final strings = context.launcher.strings;
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleSegmentedControl<int>(
        label: 'Stats (MangoHud)',
        options: [
          ConsoleSegmentedOption(
            value: 0,
            label: strings.isFrench ? 'Masquées' : 'Hidden',
          ),
          ConsoleSegmentedOption(
            value: 1,
            label: strings.isFrench ? 'IPS' : 'FPS',
          ),
          const ConsoleSegmentedOption(value: 2, label: 'Compact'),
          ConsoleSegmentedOption(
            value: 3,
            label: strings.isFrench ? 'Complet' : 'Full',
          ),
        ],
        value: level,
        onChanged: (next) =>
            ref.read(quickUiPrefsProvider.notifier).setOverlayLevel(next),
      ),
    );
  }
}

/// Session-synced performance mode segmented control fallback.
class LocalPowerModeSegments extends ConsumerWidget {
  const LocalPowerModeSegments({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(quickUiPrefsProvider.select((p) => p.powerMode));
    final strings = context.launcher.strings;
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleSegmentedControl<String>(
        options: [
          ConsoleSegmentedOption(
            value: 'low-power',
            label: strings.isFrench ? 'Éco' : 'Eco',
          ),
          ConsoleSegmentedOption(
            value: 'balanced',
            label: strings.isFrench ? 'Équilibré' : 'Balanced',
          ),
          const ConsoleSegmentedOption(value: 'performance', label: 'Perf'),
          ConsoleSegmentedOption(
            value: 'custom',
            label: strings.isFrench ? 'Perso' : 'Custom',
          ),
        ],
        value: mode,
        onChanged: (next) =>
            ref.read(quickUiPrefsProvider.notifier).setPowerMode(next),
      ),
    );
  }
}

/// Session-synced TDP slider fallback (`5–30 W`).
class LocalTdpSlider extends ConsumerWidget {
  const LocalTdpSlider({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final watts = ref.watch(quickUiPrefsProvider.select((p) => p.tdpWatts));
    final strings = context.launcher.strings;
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleSliderCard(
        label: strings.text('Power (TDP)'),
        value: watts.toDouble(),
        min: 5,
        max: 30,
        displayValue: '$watts W',
        onChanged: (next) =>
            ref.read(quickUiPrefsProvider.notifier).setTdpWatts(next.round()),
      ),
    );
  }
}

/// Session-synced FPS limit stepper fallback.
class LocalFpsStepper extends ConsumerWidget {
  const LocalFpsStepper({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fps = ref.watch(quickUiPrefsProvider.select((p) => p.fpsLimit));
    final strings = context.launcher.strings;
    final label = fps == 0
        ? (strings.isFrench ? 'Illimité' : 'No limit')
        : '$fps ${strings.isFrench ? 'IPS' : 'FPS'}';
    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleStepperRow(
        label: strings.text('FPS limit'),
        valueText: label,
        onPrev: () => ref.read(quickUiPrefsProvider.notifier).cycleFpsLimit(-1),
        onNext: () => ref.read(quickUiPrefsProvider.notifier).cycleFpsLimit(1),
      ),
    );
  }
}

List<int> _refreshOptions(List<int> screenRates) {
  if (screenRates.isEmpty) return quickRefreshRateOptions;
  final sorted = screenRates.where((hz) => hz > 0).toSet().toList()..sort();
  return sorted.isEmpty ? quickRefreshRateOptions : sorted;
}

int _stepRefresh(List<int> options, int current, int delta) {
  final idx = options.indexOf(current);
  if (idx < 0) {
    return delta > 0 ? options.first : options.last;
  }
  return options[(idx + delta + options.length) % options.length];
}

Future<void> _persistAndApplyPerfField({
  required PerfProfilesNotifier profiles,
  required PerfProfileApplier applier,
  required PerfMenuNotifier perfMenu,
  required String? appId,
  required PerfField field,
  required Object value,
}) async {
  try {
    if (appId != null) {
      await profiles.setGameField(appId, field, value);
      await applier.reapply(appId, fields: {field}, manualOverride: true);
    } else {
      await profiles.setGlobalField(field, value);
      await applier.applyHomeField(field, value);
    }
    await perfMenu.refreshLive();
  } on Object catch (e) {
    Log.perf.warning('failed to apply ${field.name} = $value', e);
  }
}

/// Refresh rate stepper wired to [perfProfilesProvider] and
/// [perfProfileApplierProvider] when [DisplayPerfState.refreshRate] is live,
/// falling back to [quickUiPrefsProvider] when unsupported or in previews.
class LocalRefreshStepper extends ConsumerWidget {
  const LocalRefreshStepper({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
    final liveRefresh = ref.watch(
      perfMenuProvider.select((p) => p.display.refreshRate),
    );
    final screenRates = ref.watch(
      perfMenuProvider.select((p) => ValueList(p.display.screenRates)),
    );
    final profileRefresh = ref.watch(
      perfProfilesProvider.select(
        (p) => appId != null
            ? p.value?.effectiveFor(appId).refreshRate
            : p.value?.activeGlobal.refreshRate,
      ),
    );
    final fallbackRefresh = ref.watch(
      quickUiPrefsProvider.select((p) => p.refreshHz),
    );
    final strings = context.launcher.strings;
    final hasLive = liveRefresh != null;
    final current = hasLive ? (profileRefresh ?? liveRefresh) : fallbackRefresh;
    final valueText = current == 0 ? strings.text('Dynamic') : '$current Hz';

    void step(int delta) {
      if (!hasLive) {
        ref.read(quickUiPrefsProvider.notifier).cycleRefreshHz(delta);
        return;
      }
      final next = _stepRefresh(_refreshOptions(screenRates), current, delta);
      if (next == current) return;
      unawaited(
        _persistAndApplyPerfField(
          profiles: ref.read(perfProfilesProvider.notifier),
          applier: ref.read(perfProfileApplierProvider),
          perfMenu: ref.read(perfMenuProvider.notifier),
          appId: appId,
          field: PerfField.refreshRate,
          value: next,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleStepperRow(
        label: strings.text('Refresh rate'),
        valueText: valueText,
        onPrev: () => step(-1),
        onNext: () => step(1),
      ),
    );
  }
}

/// Half-rate shading (VRS) toggle wired to [perfProfilesProvider] and
/// [perfProfileApplierProvider] when [DisplayPerfState.vrs] is live, falling
/// back to [quickUiPrefsProvider] when unsupported or in previews.
class LocalHalfRateShadingToggle extends ConsumerWidget {
  const LocalHalfRateShadingToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
    final liveVrs = ref.watch(perfMenuProvider.select((p) => p.display.vrs));
    final profileVrs = ref.watch(
      perfProfilesProvider.select(
        (p) => appId != null
            ? p.value?.effectiveFor(appId).vrs
            : p.value?.activeGlobal.vrs,
      ),
    );
    final fallback = ref.watch(
      quickUiPrefsProvider.select((p) => p.halfRateShading),
    );
    final strings = context.launcher.strings;
    final hasLive = liveVrs != null;
    final checked = hasLive ? (profileVrs ?? liveVrs) == VrsMode.x2 : fallback;

    void toggle() {
      if (!hasLive) {
        ref.read(quickUiPrefsProvider.notifier).toggleHalfRateShading();
        return;
      }
      final next = checked ? VrsMode.off : VrsMode.x2;
      unawaited(
        _persistAndApplyPerfField(
          profiles: ref.read(perfProfilesProvider.notifier),
          applier: ref.read(perfProfileApplierProvider),
          perfMenu: ref.read(perfMenuProvider.notifier),
          appId: appId,
          field: PerfField.vrs,
          value: next,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: context.style.surfaces.consoleRowGap),
      child: ConsoleToggleRow(
        label: strings.isFrench ? 'Ombrage demi-taux' : 'Half-rate shading',
        checked: checked,
        onTap: toggle,
      ),
    );
  }
}

/// Session-synced split GPU clock toggle + conditional frequency slider
/// (`600–1600 MHz`) matching `QuickSettingsDrawer.tsx`.
class LocalGpuClockControls extends ConsumerWidget {
  const LocalGpuClockControls({super.key, this.initialRange});

  final GpuClockRange? initialRange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:manual, :mhz) = ref.watch(
      quickUiPrefsProvider.select(
        (p) => (manual: p.manualGpuClock, mhz: p.gpuClockMhz),
      ),
    );
    final strings = context.launcher.strings;
    final gap = context.style.surfaces.consoleRowGap;
    final min = initialRange?.min ?? 600;
    final max = initialRange?.max ?? 1600;
    final clamped = mhz.clamp(min, max);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: ConsoleToggleRow(
            label: strings.isFrench
                ? 'Horloge GPU manuelle'
                : 'Manual GPU clock',
            checked: manual,
            onTap: () =>
                ref.read(quickUiPrefsProvider.notifier).toggleManualGpuClock(),
          ),
        ),
        if (manual)
          Padding(
            padding: EdgeInsets.only(bottom: gap),
            child: ConsoleSliderCard(
              label: strings.isFrench ? 'Fréquence GPU' : 'GPU frequency',
              value: clamped.toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              displayValue: '$clamped MHz',
              onChanged: (next) {
                final stepped = (next / 50).round() * 50;
                ref
                    .read(quickUiPrefsProvider.notifier)
                    .setGpuClockMhz(stepped, min: min, max: max);
              },
            ),
          ),
      ],
    );
  }
}

/// Placeholder CPU/GPU telemetry strip used when `systemMonitorProvider` has no
/// live reading on the current machine (e.g. desktop dev / goldens), keeping
/// Tab 3 visually iso to `QuickSettingsDrawer.tsx`.
class LocalTelemetryFallback extends StatelessWidget {
  const LocalTelemetryFallback({super.key});

  static const _coreLoads = [24, 18, 42, 31, 12, 28, 36, 15];

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('Live telemetry')),
            ),
            Icon(
              Icons.bolt_rounded,
              size: surfaces.consoleIconSize,
              color: style.colors.accent,
            ),
            SizedBox(width: surfaces.consoleSmallGap),
            Text('— W', style: style.text.consoleValue),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ConsoleCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.text('CPU'),
                            style: style.text.consoleRowLabel,
                          ),
                        ),
                        Text('— %', style: style.text.consoleValue),
                      ],
                    ),
                    SizedBox(height: surfaces.consoleRowGap),
                    SizedBox(
                      height: modal.perfCoreBarHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < _coreLoads.length; i++) ...[
                            if (i > 0) SizedBox(width: modal.perfCoreBarGap),
                            Expanded(
                              child: Container(
                                height: modal.perfCoreBarHeight,
                                alignment: Alignment.bottomCenter,
                                decoration: surfaces.consoleSegmentedTrack,
                                child: FractionallySizedBox(
                                  heightFactor: (_coreLoads[i] / 100.0).clamp(
                                    0.06,
                                    1.0,
                                  ),
                                  widthFactor: 1.0,
                                  child: DecoratedBox(
                                    decoration: surfaces.consoleSliderFill,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: surfaces.consoleRowGap),
            Expanded(
              child: ConsoleCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.text('GPU'),
                            style: style.text.consoleRowLabel,
                          ),
                        ),
                        Text('— %', style: style.text.consoleValue),
                      ],
                    ),
                    SizedBox(height: surfaces.consoleRowGap),
                    ClipRRect(
                      borderRadius: style.radii.pill(
                        surfaces.consoleSliderTrackHeight,
                      ),
                      child: LinearProgressIndicator(
                        value: 0,
                        minHeight: surfaces.consoleSliderTrackHeight,
                        color: style.colors.accent,
                        backgroundColor: style.colors.sliderTrack,
                      ),
                    ),
                    SizedBox(height: surfaces.consoleSmallGap),
                    Text(
                      '${strings.text('VRAM')} —',
                      style: style.text.consoleSubtitleMono,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
