// Live Performance / Telemetry tab inside the Quick Menu panel (iso-mockup
// screenshots 07 & 30):
// - Section header `Live telemetry` with dynamic-accent watts readout.
// - 2-column CPU (per-core accent mini-histogram) and GPU (accent bar + VRAM)
//   cards using ConsoleCard.
// - Optional Memory, Power & Cooling, and Active game cards.
// Watches `systemMonitorProvider`, so 1-second polling runs ONLY while this tab
// is visible on screen.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_local_controls.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_usage.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickPerfTab extends ConsumerWidget {
  const QuickPerfTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final telemetry = ref.watch(systemMonitorProvider);
    final battery = ref.watch(batteryStatusProvider);
    final gameUsage = ref.watch(gameUsageProvider);
    final style = context.style;
    final modal = style.modal;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    String watts(double value) {
      final formatted = value.toStringAsFixed(1);
      return '${strings.isFrench ? formatted.replaceAll('.', ',') : formatted} W';
    }

    final hasBatteryPower = battery?.powerWatts != null;
    final hasAny = telemetry != null || hasBatteryPower || gameUsage != null;

    if (!hasAny) {
      return const LocalTelemetryFallback();
    }

    final hasCpu =
        telemetry?.cpuPercent != null ||
        (telemetry?.corePercents.isNotEmpty ?? false) ||
        telemetry?.cpuTempC != null;
    final hasGpu =
        telemetry?.gpuPercent != null ||
        telemetry?.gpuClockMhz != null ||
        telemetry?.gpuTempC != null ||
        (telemetry?.vramUsedBytes != null && telemetry?.vramTotalBytes != null);
    final headerWatts = telemetry?.apuPowerWatts != null
        ? watts(telemetry!.apuPowerWatts!)
        : battery?.powerWatts != null
        ? '${battery!.charging ? '+' : ''}${watts(battery.powerWatts!)}'
        : null;

    return Padding(
      padding: modal.perfBodyPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ConsoleSectionLabel(strings.text('Live telemetry')),
              ),
              if (headerWatts != null) ...[
                Icon(
                  Icons.bolt_rounded,
                  size: surfaces.consoleIconSize,
                  color: style.colors.accent,
                ),
                SizedBox(width: surfaces.consoleSmallGap),
                Text(headerWatts, style: style.text.consoleValue),
              ],
            ],
          ),
          SizedBox(height: surfaces.consoleRowGap),
          if (hasCpu || hasGpu) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasCpu)
                  Expanded(
                    child: _MetricCard(
                      title: strings.text('CPU'),
                      value: _join([
                        if (telemetry?.cpuPercent case final pct?) '$pct %',
                        if (telemetry != null &&
                            telemetry.onlineCoreCount <
                                telemetry.totalCoreCount)
                          '${telemetry.onlineCoreCount}/${telemetry.totalCoreCount}',
                        if (telemetry?.cpuTempC case final temp?) '$temp °C',
                      ]),
                      extra:
                          telemetry != null && telemetry.corePercents.isNotEmpty
                          ? _CoreBars(cores: telemetry.corePercents)
                          : null,
                    ),
                  ),
                if (hasCpu && hasGpu) SizedBox(width: surfaces.consoleRowGap),
                if (hasGpu)
                  Expanded(
                    child: _MetricCard(
                      title: strings.text('GPU'),
                      value: _join([
                        if (telemetry?.gpuPercent case final pct?) '$pct %',
                        if (telemetry?.gpuTempC case final temp?) '$temp °C',
                      ]),
                      fraction: telemetry?.gpuPercent == null
                          ? null
                          : telemetry!.gpuPercent! / 100.0,
                      detail:
                          (telemetry?.vramUsedBytes != null &&
                              telemetry?.vramTotalBytes != null &&
                              telemetry!.vramTotalBytes! > 0)
                          ? '${strings.text('VRAM')} '
                                '${quickMemory(telemetry.vramUsedBytes!, strings)} / '
                                '${quickMemory(telemetry.vramTotalBytes!, strings)}'
                          : null,
                    ),
                  ),
              ],
            ),
            SizedBox(height: surfaces.consoleRowGap),
          ],
          if (telemetry?.ramUsedBytes != null &&
              telemetry?.ramTotalBytes != null &&
              telemetry!.ramTotalBytes! > 0) ...[
            _MetricCard(
              title: strings.text('Memory'),
              value:
                  '${quickMemory(telemetry.ramUsedBytes!, strings)} / '
                  '${quickMemory(telemetry.ramTotalBytes!, strings)}',
              fraction: (telemetry.ramUsedBytes! / telemetry.ramTotalBytes!)
                  .clamp(0.0, 1.0),
            ),
            SizedBox(height: surfaces.consoleRowGap),
          ],
          if (telemetry?.apuPowerWatts != null ||
              hasBatteryPower ||
              telemetry?.fanRpm != null) ...[
            _PowerCoolingCard(
              apuWatts: telemetry?.apuPowerWatts == null
                  ? null
                  : watts(telemetry!.apuPowerWatts!),
              batteryWatts: battery?.powerWatts == null
                  ? null
                  : '${battery!.charging ? '+' : ''}'
                        '${watts(battery.powerWatts!)}',
              fanRpm: telemetry?.fanRpm == null
                  ? null
                  : '${telemetry!.fanRpm} RPM',
              strings: strings,
            ),
            SizedBox(height: surfaces.consoleRowGap),
          ],
          if (gameUsage != null) ...[
            ConsoleCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConsoleSectionLabel(strings.text('Active game')),
                  SizedBox(height: surfaces.consoleSmallGap),
                  const QuickGameUsage(),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _join(List<String> parts) => parts.join(' · ');
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    this.fraction,
    this.detail,
    this.extra,
  });

  final String title;
  final String value;
  final double? fraction;
  final String? detail;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    return ConsoleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
              ),
              Text(value, style: style.text.consoleValue),
            ],
          ),
          if (fraction != null) ...[
            SizedBox(height: surfaces.consoleRowGap),
            ClipRRect(
              borderRadius: style.radii.pill(surfaces.consoleSliderTrackHeight),
              child: LinearProgressIndicator(
                value: fraction!.clamp(0.0, 1.0),
                minHeight: surfaces.consoleSliderTrackHeight,
                color: style.colors.accent,
                backgroundColor: style.colors.sliderTrack,
              ),
            ),
          ],
          if (detail != null) ...[
            SizedBox(height: surfaces.consoleSmallGap),
            Text(detail!, style: style.text.consoleSubtitleMono),
          ],
          if (extra != null) ...[
            SizedBox(height: surfaces.consoleRowGap),
            extra!,
          ],
        ],
      ),
    );
  }
}

class _CoreBars extends StatelessWidget {
  const _CoreBars({required this.cores});

  final List<int?> cores;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final surfaces = style.surfaces;
    return SizedBox(
      height: modal.perfCoreBarHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < cores.length; i++) ...[
            if (i > 0) SizedBox(width: modal.perfCoreBarGap),
            Expanded(
              child: switch (cores[i]) {
                final int pct => Container(
                  height: modal.perfCoreBarHeight,
                  alignment: Alignment.bottomCenter,
                  decoration: surfaces.consoleSegmentedTrack,
                  child: FractionallySizedBox(
                    heightFactor: (pct / 100.0).clamp(0.06, 1.0),
                    widthFactor: 1.0,
                    child: DecoratedBox(decoration: surfaces.consoleSliderFill),
                  ),
                ),
                null => DecoratedBox(
                  decoration: surfaces.consoleSegmentedTrack,
                  child: SizedBox(height: modal.perfCoreBarHeight * 0.2),
                ),
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _PowerCoolingCard extends StatelessWidget {
  const _PowerCoolingCard({
    required this.apuWatts,
    required this.batteryWatts,
    required this.fanRpm,
    required this.strings,
  });

  final String? apuWatts;
  final String? batteryWatts;
  final String? fanRpm;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    return ConsoleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleSectionLabel(strings.text('Power & Cooling')),
          SizedBox(height: surfaces.consoleSmallGap),
          if (apuWatts != null)
            _StatLine(label: strings.text('APU power'), value: apuWatts!),
          if (batteryWatts != null)
            _StatLine(
              label: strings.text('Battery power'),
              value: batteryWatts!,
            ),
          if (fanRpm != null)
            _StatLine(label: strings.text('Fan'), value: fanRpm!),
        ],
      ),
    );
  }
}

class _StatLine extends StatelessWidget {
  const _StatLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: style.modal.sliderGap / 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style.text.consoleRowDescription)),
          Text(value, style: style.text.consoleValue),
        ],
      ),
    );
  }
}
