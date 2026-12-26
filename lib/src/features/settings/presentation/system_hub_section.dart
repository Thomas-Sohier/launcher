// ISO hub & sub-menu sections for Settings › System & System information
// (SystemInfoSection.tsx).
//
// Strictly uses `context.style` and `context.motion` tokens (zero hardcoded
// colours, radii, decorations, font sizes or durations).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Full Settings › System hub: language & updates, 2-column tabular device
/// info card, live service health card (`systemHealthProvider`), and Bazzite
/// troubleshooting actions including inline-confirmed destructive launcher
/// reset.
class SystemHubSection extends ConsumerStatefulWidget {
  const SystemHubSection({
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
  ConsumerState<SystemHubSection> createState() => _SystemHubSectionState();
}

class _SystemHubSectionState extends ConsumerState<SystemHubSection> {
  bool _confirmingReset = false;
  bool _resetting = false;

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

  Future<void> _confirmLauncherReset() async {
    if (_isPreview || _resetting) return;
    setState(() => _resetting = true);
    try {
      await ref.read(configProvider.notifier).saveSettings(const Settings());
      if (!mounted) return;
      setState(() {
        _confirmingReset = false;
        _resetting = false;
      });
      ref
          .read(toastProvider.notifier)
          .show(context.launcher.strings.text('Launcher settings reset'));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _confirmingReset = false;
        _resetting = false;
      });
      ref
          .read(toastProvider.notifier)
          .error(
            context.launcher.strings.labelled('Could not save setting', error),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final settings = widget.settings;
    final fixedView = widget.fixedView;

    final screenSize =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    final SettingsView view =
        fixedView?.withScreenSize(fixedView.screenSize ?? screenSize) ??
        ref.watch(
          settingsViewProvider.select((v) => v.withScreenSize(screenSize)),
        );
    final (int? selectedRow, int? editValue) = fixedView != null
        ? (widget.fixedSelectedRow, widget.fixedEditValue)
        : ref.watch(
            settingsNavProvider.select((n) => (n.rowIndex, n.editValue)),
          );
    final liveHealthChecks = _isPreview
        ? null
        : ref.watch(systemHealthProvider).value;

    final langIdx = _rowIndex('Language');
    final updateIdx = _rowIndex('Software update');
    final channelIdx = _rowIndex('Update channel');
    final infoIdx = _rowIndex('System information');
    final logsIdx = _rowIndex('Logs');
    final healthIdx = _rowIndex('System health');
    final resetCtrlIdx = _rowIndex('Reset controller');
    final wifiIdx = _rowIndex('Restart the Wi-Fi');
    final steamIdx = _rowIndex('Force stop Steam');
    final backupIdx = _rowIndex('Export config backup');

    final activeLang = settings.language == 'en' ? 'en' : 'fr';
    final effectiveChannel = selectedRow == channelIdx && editValue != null
        ? UpdateChannel.values[editValue.clamp(
            0,
            UpdateChannel.values.length - 1,
          )]
        : settings.updateChannel;

    void save(Settings next) {
      if (_isPreview) return;
      unawaited(ref.read(configProvider.notifier).saveSettings(next));
    }

    void runAction(SettingsRowAction action) {
      if (_isPreview) return;
      unawaited(ref.read(settingsActionsProvider).execute(action));
    }

    final machineRows = _buildMachineRows(view, settings, strings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // --- Section 1: Language and updates ---
        ConsoleSectionLabel(strings.text('Language and updates')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          langIdx,
          ConsoleSegmentedControl<String>(
            label: strings.text('Interface language'),
            value: activeLang,
            focused: selectedRow == langIdx,
            options: const [
              ConsoleSegmentedOption(value: 'fr', label: 'Français'),
              ConsoleSegmentedOption(value: 'en', label: 'English'),
            ],
            onChanged: (lang) => save(settings.copyWith(language: lang)),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          channelIdx,
          ConsoleSegmentedControl<UpdateChannel>(
            label: strings.text('Update channel'),
            value: effectiveChannel,
            focused: selectedRow == channelIdx,
            options: [
              ConsoleSegmentedOption(
                value: UpdateChannel.stable,
                label: strings.text('Stable'),
              ),
              ConsoleSegmentedOption(
                value: UpdateChannel.beta,
                label: strings.text('Beta'),
              ),
            ],
            onChanged: (ch) => save(settings.copyWith(updateChannel: ch)),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          updateIdx,
          ConsoleActionRow(
            icon: Icons.refresh_rounded,
            label: strings.isFrench
                ? 'Vérifier les mises à jour'
                : 'Check for updates',
            description: 'GitHub Releases · v$kAppVersion',
            trailingText: appUpdateSummary(view, settings, strings),
            focused: selectedRow == updateIdx,
            onTap: () => runAction(SettingsRowAction.checkOrInstallUpdate),
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 2: Device (2-column tabular info card) ---
        ConsoleSectionLabel(strings.text('Device')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          infoIdx,
          _DeviceTabularCard(
            rows: machineRows,
            cardFocused: selectedRow == infoIdx,
            onTap: _isPreview
                ? null
                : () {
                    if (infoIdx >= 0) {
                      ref.read(settingsNavProvider.notifier)
                        ..selectRow(infoIdx)
                        ..openSubMenu();
                    }
                  },
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 3: Service health ---
        ConsoleSectionLabel(strings.text('Service health')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          healthIdx,
          _ServiceHealthCard(
            checks: liveHealthChecks,
            focused: selectedRow == healthIdx,
            onTap: () => runAction(SettingsRowAction.openSystemHealth),
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 4: Bazzite troubleshooting ---
        ConsoleSectionLabel(strings.text('Bazzite troubleshooting')),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          wifiIdx,
          ConsoleActionRow(
            icon: Icons.wifi_rounded,
            label: strings.text('Restart Wi-Fi driver'),
            description: strings.text(
              'Reloads the MT7922 card if no network responds',
            ),
            focused: selectedRow == wifiIdx,
            onTap: () => runAction(SettingsRowAction.restartWifi),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          resetCtrlIdx,
          ConsoleActionRow(
            icon: Icons.sports_esports_outlined,
            label: strings.text('Reset controller (InputPlumber)'),
            description: strings.text(
              'Reconnects virtual controllers and restores profiles',
            ),
            focused: selectedRow == resetCtrlIdx,
            onTap: () => runAction(SettingsRowAction.resetController),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          steamIdx,
          ConsoleActionRow(
            icon: Icons.warning_amber_rounded,
            label: strings.text('Force stop Steam'),
            description: strings.text(
              'Terminates a stuck Steam client in the background',
            ),
            focused: selectedRow == steamIdx,
            onTap: () => runAction(SettingsRowAction.forceStopSteam),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          backupIdx,
          ConsoleActionRow(
            icon: Icons.save_alt_rounded,
            label: strings.text('Export configuration backup'),
            description: strings.text(
              'Copies settings, per-game profiles and history to ~/Backups',
            ),
            focused: selectedRow == backupIdx,
            onTap: () => runAction(SettingsRowAction.exportConfigBackup),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          logsIdx,
          ConsoleActionRow(
            icon: Icons.article_outlined,
            label: strings.text('View system logs'),
            description: strings.text(
              'Shows recent launcher and Gamescope events',
            ),
            focused: selectedRow == logsIdx,
            onTap: () => runAction(SettingsRowAction.openLogs),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        if (_confirmingReset)
          ConsoleCard(
            danger: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: surfaces.consoleIconSize,
                      color: colors.danger,
                    ),
                    SizedBox(width: surfaces.consoleInlineGap),
                    Expanded(
                      child: Text(
                        strings.text('Confirm settings reset?'),
                        style: style.text.consoleRowLabel.copyWith(
                          color: colors.dangerText,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: surfaces.consoleSmallGap),
                Text(
                  strings.text(
                    'All launcher settings will return to factory defaults. Your games, profiles and saves are kept.',
                  ),
                  style: style.text.consoleRowDescription.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                SizedBox(height: surfaces.consoleRowGap),
                Row(
                  children: [
                    Expanded(
                      child: ConsoleCard(
                        onTap: _resetting
                            ? null
                            : () => setState(() => _confirmingReset = false),
                        child: Center(
                          child: Text(
                            strings.text('Cancel'),
                            style: style.text.consoleRowLabel,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: surfaces.consoleInlineGap),
                    Expanded(
                      child: ConsoleCard(
                        danger: true,
                        onTap: _resetting
                            ? null
                            : () => unawaited(_confirmLauncherReset()),
                        child: Center(
                          child: Text(
                            strings.text('Reset'),
                            style: style.text.consoleRowLabel.copyWith(
                              color: colors.dangerText,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          ConsoleActionRow(
            icon: Icons.restart_alt_rounded,
            label: strings.text('Reset launcher settings'),
            description: strings.text(
              'Restores factory defaults without touching installed games',
            ),
            destructive: true,
            onTap: _isPreview
                ? null
                : () => setState(() => _confirmingReset = true),
          ),
      ],
    );
  }
}

/// Crisp 2-column tabular view for Settings › System › System information
/// (`settings_about_1920x1080.png`) + service health card with `colors.healthy`
/// status dots.
class SystemInfoSubMenuSection extends ConsumerWidget {
  const SystemInfoSubMenuSection({
    super.key,
    required this.settings,
    required this.rows,
    required this.rowKeys,
    this.fixedView,
    this.fixedSelectedRow,
  });

  final Settings settings;
  final List<RowDef> rows;
  final List<GlobalKey> rowKeys;
  final SettingsView? fixedView;
  final int? fixedSelectedRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surfaces = context.style.surfaces;
    final strings = context.launcher.strings;

    final screenSize =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    final SettingsView view =
        fixedView?.withScreenSize(fixedView?.screenSize ?? screenSize) ??
        ref.watch(
          settingsViewProvider.select((v) => v.withScreenSize(screenSize)),
        );
    final int? selectedRow = fixedView != null
        ? fixedSelectedRow
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex));
    final liveHealthChecks = fixedView != null
        ? null
        : ref.watch(systemHealthProvider).value;

    final tableRows = [
      for (final (idx, row) in rows.indexed)
        (
          index: idx,
          label: strings.text(row.label),
          value: row.value?.call(view, settings, strings) ?? '',
          mono:
              row.label == 'Kernel' ||
              row.label == 'Uptime' ||
              row.label == 'Disk' ||
              row.label == 'External storage' ||
              row.label == 'Display' ||
              row.label == 'IP address',
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionLabel(strings.text('Device')),
        SizedBox(height: surfaces.consoleRowGap),
        _DeviceTabularCard(
          rows: tableRows,
          selectedRowIndex: selectedRow,
          rowKeys: rowKeys,
        ),
        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),
        ConsoleSectionLabel(strings.text('Service health')),
        SizedBox(height: surfaces.consoleRowGap),
        _ServiceHealthCard(checks: liveHealthChecks),
      ],
    );
  }
}

List<({int index, String label, String value, bool mono})> _buildMachineRows(
  SettingsView view,
  Settings settings,
  AppStrings strings,
) {
  final sys = view.system;
  final diskText = switch ((sys.diskFreeBytes, sys.diskTotalBytes)) {
    (final free?, final total?) => strings.diskFree(free, total),
    _ => strings.text('Unknown'),
  };
  final displayText = switch (view.screenSize) {
    final size? => strings.resolution(size),
    null => strings.text('Unknown'),
  };
  final uptimeText = switch (sys.uptime) {
    final up? => strings.uptime(up),
    null => strings.text('Unknown'),
  };
  return [
    (
      index: 0,
      label: strings.text('Machine'),
      value: sys.machine ?? strings.text('Unknown'),
      mono: false,
    ),
    (
      index: 1,
      label: strings.text('Operating system'),
      value: sys.operatingSystem ?? strings.text('Unknown'),
      mono: false,
    ),
    (
      index: 2,
      label: strings.text('Kernel'),
      value: sys.kernel ?? strings.text('Unknown'),
      mono: true,
    ),
    (index: 3, label: strings.text('Display'), value: displayText, mono: true),
    (index: 4, label: strings.text('Disk'), value: diskText, mono: true),
    (
      index: 5,
      label: strings.text('External storage'),
      value: externalStorageSummary(view, settings, strings),
      mono: true,
    ),
    (
      index: 6,
      label: strings.text('IP address'),
      value: view.address ?? strings.text('Unknown'),
      mono: true,
    ),
    (index: 7, label: strings.text('Uptime'), value: uptimeText, mono: true),
  ];
}

class _DeviceTabularCard extends StatelessWidget {
  const _DeviceTabularCard({
    required this.rows,
    this.cardFocused = false,
    this.selectedRowIndex,
    this.rowKeys,
    this.onTap,
  });

  final List<({int index, String label, String value, bool mono})> rows;
  final bool cardFocused;
  final int? selectedRowIndex;
  final List<GlobalKey>? rowKeys;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;

    return ConsoleCard(
      focused: cardFocused,
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (idx, row) in rows.indexed) ...[
            if (idx > 0) const Rule(),
            _buildTableRow(context, row, colors, surfaces),
          ],
        ],
      ),
    );
  }

  Widget _buildTableRow(
    BuildContext context,
    ({int index, String label, String value, bool mono}) row,
    LauncherColors colors,
    LauncherSurfaces surfaces,
  ) {
    final style = context.style;
    final isFocused = selectedRowIndex == row.index;
    final content = Container(
      decoration: isFocused
          ? surfaces.consoleCard(
              focused: true,
              borderRadius: style.radii.borderSm,
            )
          : null,
      padding: surfaces.consoleCardPadding,
      child: Row(
        children: [
          Text(
            row.label,
            style: style.text.consoleRowDescription.copyWith(
              color: isFocused ? colors.onSurface : colors.muted,
            ),
          ),
          SizedBox(width: surfaces.consoleSectionGap),
          Expanded(
            child: Text(
              row.value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: row.mono
                  ? style.text.consoleSubtitleMono.copyWith(
                      color: colors.rowLabel,
                    )
                  : style.text.consoleRowLabel,
            ),
          ),
        ],
      ),
    );
    final keys = rowKeys;
    if (keys != null && row.index >= 0 && row.index < keys.length) {
      return KeyedSubtree(key: keys[row.index], child: content);
    }
    return content;
  }
}

class _ServiceHealthCard extends StatelessWidget {
  const _ServiceHealthCard({this.checks, this.focused = false, this.onTap});

  /// Live health check items from [systemHealthProvider]; null or empty renders
  /// a neutral message instead of fabricated status rows.
  final List<HealthCheckItem>? checks;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    final live = checks;
    if (live == null || live.isEmpty) {
      return ConsoleCard(
        focused: focused,
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: surfaces.consoleIconSize,
              color: colors.muted,
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Expanded(
              child: Text(
                strings.text(
                  'System health checks are not available on this platform.',
                ),
                style: style.text.consoleRowDescription.copyWith(
                  color: colors.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final items = [
      for (final check in live)
        (
          service: strings.text(check.labelKey),
          detail: check.detail == null ? '' : strings.text(check.detail!),
          status: check.status,
          statusLabel: switch (check.status) {
            HealthStatus.ok => strings.text('OK'),
            HealthStatus.warning => strings.text('Warning'),
            HealthStatus.unavailable => strings.text('Unavailable'),
            HealthStatus.error => strings.text('Error'),
          },
        ),
    ];

    return ConsoleCard(
      focused: focused,
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (idx, item) in items.indexed) ...[
            if (idx > 0) const Rule(),
            Padding(
              padding: surfaces.consoleCardPadding,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.service,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleRowLabel,
                        ),
                        if (item.detail.isNotEmpty) ...[
                          SizedBox(height: surfaces.consoleSmallGap * .25),
                          Text(
                            item.detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.consoleRowDescription.copyWith(
                              color: colors.textSubtle,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: surfaces.consoleInlineGap),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipOval(
                        child: ColoredBox(
                          color: _healthStatusColor(item.status, colors),
                          child: SizedBox.square(
                            dimension: surfaces.consoleSmallGap * 1.4,
                          ),
                        ),
                      ),
                      SizedBox(width: surfaces.consoleSmallGap),
                      Text(
                        item.statusLabel,
                        style: style.text.consoleTileStatus.copyWith(
                          color: _healthStatusColor(item.status, colors),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Color _healthStatusColor(HealthStatus status, LauncherColors colors) =>
    switch (status) {
      HealthStatus.ok => colors.healthy,
      HealthStatus.warning => colors.warning,
      HealthStatus.unavailable => colors.muted,
      HealthStatus.error => colors.danger,
    };
