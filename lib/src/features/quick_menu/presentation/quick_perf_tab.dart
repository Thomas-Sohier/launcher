// Live telemetry of the Performance tab: processor and graphics cards, then
// what else the machine reports. Nothing it cannot read is shown.
// Watches `systemMonitorProvider`, so the 1-second polling runs only while this
// tab is on screen.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_usage.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickPerfTab extends ConsumerWidget {
  const QuickPerfTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final telemetry = ref.watch(systemMonitorProvider);
    final battery = ref.watch(batteryStatusProvider);
    final gameUsage = ref.watch(gameUsageProvider);
    final targetAppId = ref.watch(
      perfMenuProvider.select((p) => p.targetAppId),
    );
    final vramLimitMb = ref.watch(
      perfProfilesProvider.select((p) {
        final profiles = p.value;
        if (profiles == null) return null;
        return targetAppId == null
            ? profiles.activeGlobal.vramLimitMb
            : profiles.effectiveFor(targetAppId).vramLimitMb;
      }),
    );
    final memory = telemetry?.resolveMemory(vramLimitMb: vramLimitMb);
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

    if (!hasAny) return const SizedBox.shrink();

    final hasCpu =
        telemetry?.cpuPercent != null ||
        (telemetry?.corePercents.isNotEmpty ?? false) ||
        telemetry?.cpuTempC != null;
    final hasGpu =
        telemetry?.gpuPercent != null ||
        telemetry?.gpuClockMhz != null ||
        telemetry?.gpuTempC != null;
    final hasRam = memory?.hasRam ?? false;
    final hasVram = memory?.hasVram ?? false;
    final headerWatts = telemetry?.apuPowerWatts != null
        ? watts(telemetry!.apuPowerWatts!)
        : battery?.powerWatts != null
        ? '${battery!.charging ? '+' : ''}${watts(battery.powerWatts!)}'
        : null;

    return Padding(
      padding: EdgeInsets.only(top: modal.quickBlockGap),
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
                  LucideIcons.activity,
                  size: modal.perfTelemetryIconSize,
                  color: style.colors.accent,
                ),
                SizedBox(width: surfaces.consoleSmallGap),
                Text(headerWatts, style: style.text.quickReading),
              ],
            ],
          ),
          if (hasCpu || hasGpu) ...[
            SizedBox(height: surfaces.consoleRowGap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasCpu)
                    Expanded(
                      child: _MetricCard(
                        title: 'CPU',
                        value: _join([
                          if (telemetry?.cpuPercent case final pct?) '$pct %',
                          if (telemetry != null &&
                              telemetry.onlineCoreCount <
                                  telemetry.totalCoreCount)
                            '${telemetry.onlineCoreCount}/${telemetry.totalCoreCount}',
                          if (telemetry?.cpuTempC case final temp?) '$temp °C',
                        ]),
                        extra:
                            telemetry != null &&
                                telemetry.corePercents.isNotEmpty
                            ? _CoreBars(cores: telemetry.corePercents)
                            : null,
                      ),
                    ),
                  if (hasCpu && hasGpu) SizedBox(width: surfaces.consoleRowGap),
                  if (hasGpu)
                    Expanded(
                      child: _MetricCard(
                        title: 'GPU',
                        value: _join([
                          if (telemetry?.gpuPercent case final pct?) '$pct %',
                          if (telemetry?.gpuTempC case final temp?) '$temp °C',
                        ]),
                        fraction: telemetry?.gpuPercent == null
                            ? null
                            : telemetry!.gpuPercent! / 100.0,
                        detail: telemetry?.gpuClockMhz == null
                            ? null
                            : '${telemetry!.gpuClockMhz} MHz',
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (hasRam || hasVram) ...[
            SizedBox(height: surfaces.consoleRowGap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasRam)
                    Expanded(
                      child: _MetricCard(
                        title: strings.text('Memory'),
                        value: quickMemoryOf(
                          memory!.ramUsedBytes!,
                          memory.ramTotalBytes!,
                          strings,
                        ),
                        fraction: (memory.ramUsedBytes! / memory.ramTotalBytes!)
                            .clamp(0.0, 1.0),
                      ),
                    ),
                  if (hasRam && hasVram)
                    SizedBox(width: surfaces.consoleRowGap),
                  if (hasVram)
                    Expanded(
                      child: _MetricCard(
                        title: strings.text('VRAM'),
                        value: quickMemoryOf(
                          memory!.vramUsedBytes!,
                          memory.vramTotalBytes!,
                          strings,
                        ),
                        fraction:
                            (memory.vramUsedBytes! / memory.vramTotalBytes!)
                                .clamp(0.0, 1.0),
                      ),
                    ),
                ],
              ),
            ),
          ],
          // The first of the two powers is next to the title.
          if ((telemetry?.apuPowerWatts != null && hasBatteryPower) ||
              telemetry?.fanRpm != null) ...[
            SizedBox(height: surfaces.consoleRowGap),
            _PowerCoolingCard(
              batteryWatts:
                  battery?.powerWatts == null ||
                      telemetry?.apuPowerWatts == null
                  ? null
                  : '${battery!.charging ? '+' : ''}'
                        '${watts(battery.powerWatts!)}',
              fanRpm: telemetry?.fanRpm == null
                  ? null
                  : '${telemetry!.fanRpm} RPM',
              strings: strings,
            ),
          ],
          if (gameUsage != null) ...[
            SizedBox(height: surfaces.consoleRowGap),
            Container(
              padding: modal.perfCardPadding,
              decoration: surfaces.quickRecessedCard,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    strings.text('Active game'),
                    style: style.text.quickCardTitle,
                  ),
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
    return Container(
      padding: style.modal.perfCardPadding,
      decoration: surfaces.quickRecessedCard,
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
                  style: style.text.quickCardTitle,
                ),
              ),
              Text(
                value,
                style: style.text.quickReading.copyWith(
                  color: style.colors.rowLabel,
                ),
              ),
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
            SizedBox(height: style.modal.perfLineGap),
            Text(
              detail!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.quickReadingSmall,
            ),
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
              // A core put to sleep leaves its place empty.
              child: switch (cores[i]) {
                null => const SizedBox.shrink(),
                final int percent => FractionallySizedBox(
                  alignment: Alignment.bottomCenter,
                  heightFactor: (percent / 100).clamp(0.06, 1.0),
                  child: Opacity(
                    opacity: modal.perfCoreBarOpacity,
                    child: DecoratedBox(decoration: surfaces.perfCoreBar),
                  ),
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
    required this.batteryWatts,
    required this.fanRpm,
    required this.strings,
  });

  final String? batteryWatts;
  final String? fanRpm;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    return Container(
      padding: style.modal.perfCardPadding,
      decoration: surfaces.quickRecessedCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.text('Power & Cooling'),
            style: style.text.quickCardTitle,
          ),
          SizedBox(height: surfaces.consoleSmallGap),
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
      padding: style.modal.statLinePadding,
      child: Row(
        children: [
          Expanded(child: Text(label, style: style.text.consoleRowDescription)),
          Text(value, style: style.text.quickReading),
        ],
      ),
    );
  }
}
