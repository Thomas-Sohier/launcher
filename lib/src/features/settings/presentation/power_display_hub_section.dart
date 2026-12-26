// ISO hub section for Settings › Power & display
// (PowerDisplaySettingsSection.tsx).
//
// Strictly uses `context.style` and `context.motion` tokens (zero hardcoded
// colours, radii, decorations, font sizes or durations).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_ui_prefs_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Full Settings › Power & display hub: Legion Go 8.8" display & smart dock,
/// battery charge limit & fan curve, AC/Battery automatic profile, and Auto
/// Eco mode.
class PowerDisplayHubSection extends ConsumerStatefulWidget {
  const PowerDisplayHubSection({
    super.key,
    required this.settings,
    required this.rows,
    required this.rowKeys,
    this.fixedView,
    this.fixedSelectedRow,
    this.fixedEditValue,
  });

  final Settings settings;
  final List<RowDef> rows;
  final List<GlobalKey> rowKeys;
  final SettingsView? fixedView;
  final int? fixedSelectedRow;
  final int? fixedEditValue;

  @override
  ConsumerState<PowerDisplayHubSection> createState() =>
      _PowerDisplayHubSectionState();
}

class _PowerDisplayHubSectionState
    extends ConsumerState<PowerDisplayHubSection> {
  // Local UI state for panel resolution and fan curve — no dedicated
  // OS/hardware control ports exist for these yet. HDR and native refresh rate
  // sync with live/session providers outside isolated previews.
  String _panelResolution = '1920x1200';
  int _panelRefreshHz = 144;
  bool _hdrFallback = false;
  String _fanProfile = 'auto';

  bool get _isPreview => widget.fixedView != null;

  int _rowIndex(String label) =>
      widget.rows.indexWhere((r) => r.label == label);

  Widget _keyed(int index, Widget child) {
    final wrapped = index >= 0
        ? Touchable(
            target: TouchItem(TouchArea.settingsRow, index),
            child: child,
          )
        : child;
    if (index >= 0 && index < widget.rowKeys.length) {
      return KeyedSubtree(key: widget.rowKeys[index], child: wrapped);
    }
    return wrapped;
  }

  void _save(Settings next) {
    if (_isPreview || next == widget.settings) return;
    unawaited(_persist(next));
  }

  Future<void> _persist(Settings next) async {
    try {
      await ref.read(configProvider.notifier).saveSettings(next);
    } catch (error) {
      if (!mounted) return;
      ref
          .read(toastProvider.notifier)
          .error(
            context.launcher.strings.labelled('Could not save setting', error),
          );
    }
  }

  Future<void> _setNativeRefreshHz(int hz) async {
    try {
      await ref
          .read(perfProfilesProvider.notifier)
          .setGlobalField(PerfField.refreshRate, hz);
      await ref
          .read(perfProfileApplierProvider)
          .applyHomeField(PerfField.refreshRate, hz);
      await ref.read(perfMenuProvider.notifier).refreshLive();
    } on Object catch (error) {
      Log.perf.warning('failed to apply refreshRate = $hz', error);
    }
  }

  T _cycle<T>(List<T> options, T current, int delta) {
    final idx = options.indexOf(current);
    final safeIdx = idx < 0 ? 0 : idx;
    return options[(safeIdx + delta + options.length) % options.length];
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    final settings = widget.settings;
    final energy = settings.energy;
    final powerProfile = settings.powerProfile;
    final eco = settings.eco;

    final fixedView = widget.fixedView;
    final (int? selectedRow, int? editValue) = fixedView != null
        ? (widget.fixedSelectedRow, widget.fixedEditValue)
        : ref.watch(
            settingsNavProvider.select((n) => (n.rowIndex, n.editValue)),
          );
    final ChargeLimit chargeLimit = fixedView != null
        ? fixedView.chargeLimit
        : ref.watch(settingsViewProvider.select((v) => v.chargeLimit));
    final bool hdrEnabled = fixedView != null
        ? _hdrFallback
        : ref.watch(quickUiPrefsProvider.select((p) => p.hdr));
    final int? liveRefresh = fixedView != null
        ? null
        : ref.watch(perfMenuProvider.select((p) => p.display.refreshRate));
    final Iterable<int> screenRates = fixedView != null
        ? const <int>[]
        : ref.watch(
            perfMenuProvider.select((p) => ValueList(p.display.screenRates)),
          );
    final int? profileRefresh = fixedView != null
        ? null
        : ref.watch(
            perfProfilesProvider.select(
              (p) => p.value?.activeGlobal.refreshRate,
            ),
          );
    final int fallbackRefresh = fixedView != null
        ? _panelRefreshHz
        : ref.watch(quickUiPrefsProvider.select((p) => p.refreshHz));
    final bool hasLiveRefresh = fixedView == null && liveRefresh != null;
    final int refreshHz = fixedView != null
        ? _panelRefreshHz
        : hasLiveRefresh
        ? (profileRefresh ?? liveRefresh)
        : fallbackRefresh;
    final List<int> refreshOptions = () {
      if (fixedView != null) return const [60, 144];
      if (!hasLiveRefresh) return quickRefreshRateOptions;
      final sorted = screenRates.where((hz) => hz > 0).toSet().toList()..sort();
      return sorted.isEmpty ? quickRefreshRateOptions : sorted;
    }();

    final screenOffIdx = _rowIndex('Screen off');
    final autoSleepIdx = _rowIndex('Auto sleep');
    final smartDockIdx = _rowIndex('Smart dock mode');
    final chargeLimitIdx = _rowIndex('Charge limit');
    final lowBatteryIdx = _rowIndex('Low battery warning');
    final lowCtrlIdx = _rowIndex('Controller low battery warning');
    final autoEcoIdx = _rowIndex('Auto eco mode');
    final acBatteryIdx = _rowIndex('AC / Battery profile');

    String labelFor(int idx, String fallback) {
      if (idx < 0 || idx >= widget.rows.length) return fallback;
      final editor = widget.rows[idx].editor;
      if (selectedRow == idx && editValue != null && editor != null) {
        return editor.label(settings, editValue, strings);
      }
      return fallback;
    }

    final screenOffText = labelFor(
      screenOffIdx,
      energy.screenOffMinutes == 0
          ? strings.text('Never')
          : '${energy.screenOffMinutes} min',
    );
    final autoSleepText = labelFor(
      autoSleepIdx,
      energy.autoSleepMinutes == 0
          ? strings.text('Never')
          : '${energy.autoSleepMinutes} min',
    );
    final lowBatteryText = labelFor(
      lowBatteryIdx,
      energy.lowBatteryWarningPercent == 0
          ? (strings.isFrench ? 'Désactivée' : 'Disabled')
          : '${energy.lowBatteryWarningPercent} %',
    );
    final lowCtrlText = labelFor(
      lowCtrlIdx,
      energy.lowControllerBatteryWarningPercent == 0
          ? (strings.isFrench ? 'Désactivée' : 'Disabled')
          : '${energy.lowControllerBatteryWarningPercent} %',
    );

    final acSummary = powerProfile.enabled
        ? (strings.isFrench
              ? 'Secteur ${powerProfile.acTdpWatts} W/${powerProfile.acRefreshRate} Hz · Bat. ${powerProfile.batteryTdpWatts} W/${powerProfile.batteryRefreshRate} Hz'
              : 'AC ${powerProfile.acTdpWatts} W/${powerProfile.acRefreshRate} Hz · Bat. ${powerProfile.batteryTdpWatts} W/${powerProfile.batteryRefreshRate} Hz')
        : (strings.isFrench ? 'Désactivé' : 'Disabled');
    final ecoSummary = eco.enabled
        ? (strings.isFrench
              ? '≤ ${eco.thresholdPercent} % → ${eco.tdpWatts} W · ${eco.fpsLimit} IPS'
              : '≤ ${eco.thresholdPercent} % → ${eco.tdpWatts} W · ${eco.fpsLimit} FPS')
        : (strings.isFrench ? 'Désactivé' : 'Disabled');

    void openGameConfig() {
      if (_isPreview) return;
      final perfCategory = kSettingsSchema.indexWhere(
        (c) => c.embedsGameConfig,
      );
      if (perfCategory >= 0) {
        ref.read(settingsNavProvider.notifier).selectCategory(perfCategory);
      } else {
        ref.read(settingsNavProvider.notifier).openGameConfig();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // --- Section 1: Legion Go display (8.8″) and dock ---
        ConsoleSectionLabel(strings.text('Legion Go display (8.8″) and dock')),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSegmentedControl<String>(
          label: strings.text('Default resolution'),
          value: _panelResolution,
          options: const [
            ConsoleSegmentedOption(value: '1280x800', label: '800p'),
            ConsoleSegmentedOption(value: '1920x1200', label: '1200p'),
            ConsoleSegmentedOption(value: '2560x1600', label: '1600p'),
          ],
          onChanged: (v) => setState(() => _panelResolution = v),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSegmentedControl<int>(
          label: strings.text('Native refresh rate'),
          value: refreshHz,
          options: [
            for (final hz in refreshOptions)
              ConsoleSegmentedOption(value: hz, label: '$hz Hz'),
          ],
          onChanged: (hz) {
            if (_isPreview) {
              setState(() => _panelRefreshHz = hz);
            } else if (hasLiveRefresh) {
              if (hz == refreshHz) return;
              unawaited(_setNativeRefreshHz(hz));
            } else {
              ref.read(quickUiPrefsProvider.notifier).setRefreshHz(hz);
            }
          },
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: 'HDR',
          description: strings.text('Synced with the quick menu'),
          checked: hdrEnabled,
          onTap: () {
            if (_isPreview) {
              setState(() => _hdrFallback = !_hdrFallback);
            } else {
              ref.read(quickUiPrefsProvider.notifier).toggleHdr();
            }
          },
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          smartDockIdx,
          ConsoleToggleRow(
            label: strings.text('Smart dock mode'),
            description: strings.text(
              'Turns off the internal display and routes audio to HDMI when an external display is detected',
            ),
            checked: energy.smartDock,
            focused: selectedRow == smartDockIdx,
            onTap: () => _save(
              settings.copyWith(
                energy: energy.copyWith(smartDock: !energy.smartDock),
              ),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          screenOffIdx,
          ConsoleStepperRow(
            label: strings.text('Screen off'),
            description: strings.text(
              'Idle on the home screen · the console stays awake',
            ),
            valueText: screenOffText,
            focused: selectedRow == screenOffIdx,
            onPrev: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  screenOffMinutes: _cycle(
                    EnergySettings.screenOffChoices,
                    energy.screenOffMinutes,
                    -1,
                  ),
                ),
              ),
            ),
            onNext: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  screenOffMinutes: _cycle(
                    EnergySettings.screenOffChoices,
                    energy.screenOffMinutes,
                    1,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          autoSleepIdx,
          ConsoleStepperRow(
            label: strings.text('Automatic sleep'),
            description: strings.text('On battery after the screen turns off'),
            valueText: autoSleepText,
            focused: selectedRow == autoSleepIdx,
            onPrev: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  autoSleepMinutes: _cycle(
                    EnergySettings.autoSleepChoices,
                    energy.autoSleepMinutes,
                    -1,
                  ),
                ),
              ),
            ),
            onNext: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  autoSleepMinutes: _cycle(
                    EnergySettings.autoSleepChoices,
                    energy.autoSleepMinutes,
                    1,
                  ),
                ),
              ),
            ),
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 2: Battery and fan ---
        ConsoleSectionLabel(strings.text('Battery and fan')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          chargeLimitIdx,
          Opacity(
            opacity: _isPreview || chargeLimit.isSupported
                ? 1
                : style.settings.disabledRowOpacity,
            child: ConsoleToggleRow(
              label: strings.text('Limit charge to 80 %'),
              description: _isPreview || chargeLimit.isSupported
                  ? strings.text(
                      'Preserves battery health while the Legion Go stays plugged in or docked',
                    )
                  : strings.text('Not supported on this machine'),
              checked: chargeLimit == ChargeLimit.on,
              focused: selectedRow == chargeLimitIdx,
              onTap: _isPreview
                  ? null
                  : () => unawaited(
                      ref
                          .read(settingsActionsProvider)
                          .execute(SettingsRowAction.toggleChargeLimit),
                    ),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleSegmentedControl<String>(
          label: strings.text('Fan curve (Z1 Extreme)'),
          value: _fanProfile,
          options: [
            ConsoleSegmentedOption(
              value: 'quiet',
              label: strings.text('Quiet'),
            ),
            const ConsoleSegmentedOption(value: 'auto', label: 'Auto'),
            const ConsoleSegmentedOption(value: 'turbo', label: 'Turbo'),
          ],
          onChanged: (v) => setState(() => _fanProfile = v),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          lowBatteryIdx,
          ConsoleStepperRow(
            label: strings.text('Low battery warning (console)'),
            valueText: lowBatteryText,
            focused: selectedRow == lowBatteryIdx,
            onPrev: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  lowBatteryWarningPercent: _cycle(
                    EnergySettings.lowBatteryWarningChoices,
                    energy.lowBatteryWarningPercent,
                    -1,
                  ),
                ),
              ),
            ),
            onNext: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  lowBatteryWarningPercent: _cycle(
                    EnergySettings.lowBatteryWarningChoices,
                    energy.lowBatteryWarningPercent,
                    1,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          lowCtrlIdx,
          ConsoleStepperRow(
            label: strings.text('Low battery warning (TrueStrike controllers)'),
            description: strings.text(
              'Monitors the left and right controllers separately',
            ),
            valueText: lowCtrlText,
            focused: selectedRow == lowCtrlIdx,
            onPrev: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  lowControllerBatteryWarningPercent: _cycle(
                    EnergySettings.lowBatteryWarningChoices,
                    energy.lowControllerBatteryWarningPercent,
                    -1,
                  ),
                ),
              ),
            ),
            onNext: () => _save(
              settings.copyWith(
                energy: energy.copyWith(
                  lowControllerBatteryWarningPercent: _cycle(
                    EnergySettings.lowBatteryWarningChoices,
                    energy.lowControllerBatteryWarningPercent,
                    1,
                  ),
                ),
              ),
            ),
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 3: AC / Battery profile ---
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('AC / Battery profile')),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Flexible(
              child: Text(
                acSummary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: style.text.consoleSubtitleMono.copyWith(
                  color: colors.textSubtle,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          acBatteryIdx,
          ConsoleToggleRow(
            label: strings.text('Automatic AC / Battery switching'),
            description: strings.text(
              'Adjusts TDP and refresh rate based on power source (per-game profiles take priority)',
            ),
            checked: powerProfile.enabled,
            focused: selectedRow == acBatteryIdx,
            onTap: () => _save(
              settings.copyWith(
                powerProfile: powerProfile.copyWith(
                  enabled: !powerProfile.enabled,
                ),
              ),
            ),
          ),
        ),
        if (powerProfile.enabled) ...[
          SizedBox(height: surfaces.consoleRowGap),
          ConsoleCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConsoleSliderCard(
                  label: strings.text('TDP on AC'),
                  value: powerProfile.acTdpWatts.toDouble(),
                  min: PowerProfileSettings.minTdpWatts.toDouble(),
                  max: PowerProfileSettings.maxTdpWatts.toDouble(),
                  displayValue: '${powerProfile.acTdpWatts} W',
                  onChanged: (v) => _save(
                    settings.copyWith(
                      powerProfile: powerProfile.copyWith(
                        acTdpWatts: v.round().clamp(
                          PowerProfileSettings.minTdpWatts,
                          PowerProfileSettings.maxTdpWatts,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: surfaces.consoleRowGap),
                ConsoleSegmentedControl<int>(
                  label: strings.text('Refresh rate on AC'),
                  value: powerProfile.acRefreshRate,
                  options: const [
                    ConsoleSegmentedOption(value: 60, label: '60 Hz'),
                    ConsoleSegmentedOption(value: 144, label: '144 Hz'),
                  ],
                  onChanged: (hz) => _save(
                    settings.copyWith(
                      powerProfile: powerProfile.copyWith(acRefreshRate: hz),
                    ),
                  ),
                ),
                SizedBox(height: surfaces.consoleRowGap),
                ConsoleSliderCard(
                  label: strings.text('TDP on battery'),
                  value: powerProfile.batteryTdpWatts.toDouble(),
                  min: PowerProfileSettings.minTdpWatts.toDouble(),
                  max: PowerProfileSettings.maxTdpWatts.toDouble(),
                  displayValue: '${powerProfile.batteryTdpWatts} W',
                  onChanged: (v) => _save(
                    settings.copyWith(
                      powerProfile: powerProfile.copyWith(
                        batteryTdpWatts: v.round().clamp(
                          PowerProfileSettings.minTdpWatts,
                          PowerProfileSettings.maxTdpWatts,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: surfaces.consoleRowGap),
                ConsoleSegmentedControl<int>(
                  label: strings.text('Refresh rate on battery'),
                  value: powerProfile.batteryRefreshRate,
                  options: const [
                    ConsoleSegmentedOption(value: 60, label: '60 Hz'),
                    ConsoleSegmentedOption(value: 144, label: '144 Hz'),
                  ],
                  onChanged: (hz) => _save(
                    settings.copyWith(
                      powerProfile: powerProfile.copyWith(
                        batteryRefreshRate: hz,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 4: Automatic Eco mode ---
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('Automatic Eco mode')),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Flexible(
              child: Text(
                ecoSummary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: style.text.consoleSubtitleMono.copyWith(
                  color: colors.textSubtle,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          autoEcoIdx,
          ConsoleToggleRow(
            label: strings.text('Enable Eco mode below a battery threshold'),
            description: strings.text(
              'Automatically caps power and frame rate to finish your session',
            ),
            checked: eco.enabled,
            focused: selectedRow == autoEcoIdx,
            onTap: () => _save(
              settings.copyWith(eco: eco.copyWith(enabled: !eco.enabled)),
            ),
          ),
        ),
        if (eco.enabled) ...[
          SizedBox(height: surfaces.consoleRowGap),
          ConsoleCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConsoleSliderCard(
                  label: strings.text('Trigger threshold'),
                  value: eco.thresholdPercent.toDouble(),
                  min: BatteryEcoSettings.minThresholdPercent.toDouble(),
                  max: BatteryEcoSettings.maxThresholdPercent.toDouble(),
                  displayValue: '≤ ${eco.thresholdPercent} %',
                  onChanged: (v) => _save(
                    settings.copyWith(
                      eco: eco.copyWith(
                        thresholdPercent: ((v / 5).round() * 5).clamp(
                          BatteryEcoSettings.minThresholdPercent,
                          BatteryEcoSettings.maxThresholdPercent,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: surfaces.consoleRowGap),
                ConsoleSliderCard(
                  label: strings.text('TDP cap in Eco mode'),
                  value: eco.tdpWatts.toDouble(),
                  min: BatteryEcoSettings.minTdpWatts.toDouble(),
                  max: BatteryEcoSettings.maxTdpWatts.toDouble(),
                  displayValue: '${eco.tdpWatts} W',
                  onChanged: (v) => _save(
                    settings.copyWith(
                      eco: eco.copyWith(
                        tdpWatts: v.round().clamp(
                          BatteryEcoSettings.minTdpWatts,
                          BatteryEcoSettings.maxTdpWatts,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: surfaces.consoleRowGap),
                ConsoleStepperRow(
                  label: strings.text('Frame rate limit in Eco mode'),
                  valueText: strings.isFrench
                      ? '${eco.fpsLimit} IPS'
                      : '${eco.fpsLimit} FPS',
                  onPrev: () => _save(
                    settings.copyWith(
                      eco: eco.copyWith(
                        fpsLimit: _cycle(
                          BatteryEcoSettings.fpsChoices,
                          eco.fpsLimit,
                          -1,
                        ),
                      ),
                    ),
                  ),
                  onNext: () => _save(
                    settings.copyWith(
                      eco: eco.copyWith(
                        fpsLimit: _cycle(
                          BatteryEcoSettings.fpsChoices,
                          eco.fpsLimit,
                          1,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        ConsoleActionRow(
          icon: Icons.speed_rounded,
          label: strings.text('Open performance & game profiles'),
          description: strings.text(
            'Manual TDP settings, GPU clock, OptiScaler, MAKO and per-game profiles',
          ),
          onTap: openGameConfig,
        ),
      ],
    );
  }
}
