// Settings › Connections › Wi-Fi networks › a saved network:
// Breadcrumb, network summary, band segmented control, BSSID pinning with
// collapsible MT7922 / Moonlight help box, 2-column link telemetry table, and
// maintenance actions.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/settings/application/connection_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class WifiNetworkPage extends ConsumerStatefulWidget {
  const WifiNetworkPage({
    super.key,
    this.fixedNav,
    this.fixedPage,
    required this.ssid,
  });

  /// Navigation and content frozen for previews.
  final SettingsNavState? fixedNav;
  final WifiPage? fixedPage;
  final String ssid;

  @override
  ConsumerState<WifiNetworkPage> createState() => _WifiNetworkPageState();
}

class _WifiNetworkPageState extends ConsumerState<WifiNetworkPage> {
  final ScrollController _scrollController = ScrollController();
  final Map<WifiPageItem, GlobalKey> _itemKeys = {
    for (final item in WifiPageItem.values) item: GlobalKey(),
  };

  bool _showPinHelp = true;
  bool _autoConnect = true;

  bool get _isPreview => widget.fixedPage != null || widget.fixedNav != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollToSelected(animate: false),
    );
    if (widget.fixedNav == null) {
      ref.listenManual(
        settingsNavProvider.select((n) => n.rowIndex),
        (_, _) => WidgetsBinding.instance.addPostFrameCallback(
          (_) => _scrollToSelected(animate: true),
        ),
      );
    }
  }

  @override
  void didUpdateWidget(covariant WifiNetworkPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fixedNav?.rowIndex != oldWidget.fixedNav?.rowIndex ||
        widget.ssid != oldWidget.ssid) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToSelected(animate: false),
      );
    }
  }

  void _scrollToSelected({required bool animate}) {
    if (!mounted || !_scrollController.hasClients) return;
    final page =
        widget.fixedPage ??
        (widget.fixedNav != null
            ? null
            : ref.read(wifiPageProvider(widget.ssid)));
    final rowIndex =
        widget.fixedNav?.rowIndex ??
        (widget.fixedPage != null
            ? null
            : ref.read(settingsNavProvider).rowIndex);
    if (page == null || rowIndex == null) return;
    final item = page.items.elementAtOrNull(rowIndex);
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    if (item == null ||
        item == WifiPageItem.link ||
        item == WifiPageItem.band) {
      _scrollController.scrollTo(0, motion: motion);
      return;
    }
    final target = _itemKeys[item]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: item == WifiPageItem.hardwareAddress ? .55 : .35,
      duration: motion.medium,
      curve: motion.standard,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    if (widget.fixedPage == null) {
      ref.watch(wifiPageCursorProvider(widget.ssid));
    }
    final WifiPage? page =
        widget.fixedPage ?? ref.watch(wifiPageProvider(widget.ssid));
    // Forgotten or out of range: the navigation is on its way back.
    if (page == null) return const SizedBox.shrink();

    final rowIndex =
        widget.fixedNav?.rowIndex ??
        ref.watch(settingsNavProvider.select((n) => n.rowIndex));
    final items = page.items;
    final selectedItem = rowIndex == null
        ? null
        : items.elementAtOrNull(rowIndex);

    final network = page.network;
    final details = page.details;
    final isConnected = network.link == ConnectionLink.connected;

    int indexOf(WifiPageItem item) => items.indexOf(item);

    final activeBand =
        details.band ??
        (network.band != WifiBand.automatic ? network.band : null);
    final bandLabel = activeBand != null
        ? strings.text(activeBand.label)
        : strings.text(network.band.label);
    final summaryParts = <String>[
      bandLabel,
      if (details.speedMbps case final speed?)
        if (strings.isFrench) '$speed Mbit/s' else '$speed Mbps',
      strings.text(network.stays ? 'Pinned AP' : 'Auto roaming'),
    ];

    final bandOptions = [
      for (final choice in network.bandChoices)
        ConsoleSegmentedOption<WifiBand>(
          value: choice,
          label: choice == WifiBand.automatic
              ? 'Auto'
              : strings.text(choice.label),
        ),
    ];

    final telemetryRows = _buildTelemetryRows(page, strings);

    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        key: PageStorageKey('settings-wifi-${widget.ssid}'),
        controller: _scrollController,
        padding: style.settings.contentPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConsoleCategoryHeading(
              icon: Icons.wifi_rounded,
              title: strings.text('Connections'),
              subtitle: settingsCategorySubtitle('Connections'),
            ),

            // --- Breadcrumb + live connection status ---
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Touchable(
                        target: const TouchKey(NavKey.b),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _isPreview
                              ? null
                              : () => ref
                                    .read(settingsNavProvider.notifier)
                                    .closeSubPage(),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_back_rounded,
                                size: surfaces.consoleIconSize * .78,
                                color: colors.textSecondary,
                              ),
                              SizedBox(width: surfaces.consoleSmallGap),
                              Text(
                                strings.text('Connections'),
                                style: style.text.consoleRowDescription
                                    .copyWith(color: colors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(width: surfaces.consoleInlineGap),
                      Text(
                        '/',
                        style: style.text.consoleRowDescription.copyWith(
                          color: colors.textSubtle,
                        ),
                      ),
                      SizedBox(width: surfaces.consoleInlineGap),
                      Flexible(
                        child: Text(
                          network.ssid,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleRowDescription.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: surfaces.consoleInlineGap),
                Text(
                  isConnected
                      ? (strings.isFrench ? 'Connecté' : 'Connected')
                      : network.saved
                      ? strings.text('Saved')
                      : strings.text('In range'),
                  style: style.text.consoleTileStatus.copyWith(
                    color: isConnected ? colors.accent : colors.muted,
                  ),
                ),
              ],
            ),

            SizedBox(height: surfaces.consoleRowGap * 1.4),

            // --- Network summary card ---
            KeyedSubtree(
              key: _itemKeys[WifiPageItem.link],
              child: Touchable(
                target: TouchItem(
                  TouchArea.settingsRow,
                  indexOf(WifiPageItem.link),
                ),
                child: ConsoleCard(
                  focused: selectedItem == WifiPageItem.link,
                  child: Row(
                    children: [
                      _WifiBadge(active: isConnected),
                      SizedBox(width: surfaces.consoleInlineGap * 1.4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              network.ssid,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style.text.consoleTopBarTitle,
                            ),
                            SizedBox(height: surfaces.consoleSmallGap * .4),
                            Text(
                              summaryParts.join('  ·  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style.text.consoleSubtitleMono,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: surfaces.consoleInlineGap),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _isPreview
                            ? null
                            : () => ref
                                  .read(connectionActionsProvider)
                                  .toggleWifi(network),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: surfaces.consoleInlineGap * 1.4,
                            vertical: surfaces.consoleSmallGap * 1.2,
                          ),
                          decoration: isConnected
                              ? surfaces.quickTile(on: false)
                              : surfaces.consoleSegment(selected: true),
                          child: Text(
                            isConnected
                                ? strings.text('Disconnect')
                                : (strings.isFrench
                                      ? 'Se connecter'
                                      : 'Connect'),
                            style: style.text.consoleSegmentLabel.copyWith(
                              color: isConnected
                                  ? colors.rowLabel
                                  : colors.accentOn,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            SizedBox(height: surfaces.consoleSectionGap),

            // --- Section: Gaming stability & radio band ---
            ConsoleSectionLabel(
              strings.text('Gaming stability and radio band'),
            ),
            SizedBox(height: surfaces.consoleRowGap),

            if (items.contains(WifiPageItem.band)) ...[
              KeyedSubtree(
                key: _itemKeys[WifiPageItem.band],
                child: Touchable(
                  target: TouchItem(
                    TouchArea.settingsRow,
                    indexOf(WifiPageItem.band),
                  ),
                  child: ConsoleSegmentedControl<WifiBand>(
                    label: network.band == WifiBand.automatic
                        ? (strings.isFrench
                              ? 'Bande de fréquence · Auto${details.band != null ? ' (${strings.text(details.band!.label)})' : ''}'
                              : 'Frequency band · Auto${details.band != null ? ' (${strings.text(details.band!.label)})' : ''}')
                        : (strings.isFrench
                              ? 'Bande de fréquence · ${strings.text(network.band.label)} forcée'
                              : 'Frequency band · ${strings.text(network.band.label)} forced'),
                    valueLabel: network.band == WifiBand.automatic
                        ? 'Auto'
                        : strings.text(network.band.label),
                    options: bandOptions,
                    value: network.band,
                    focused: selectedItem == WifiPageItem.band,
                    onChanged: _isPreview
                        ? null
                        : (band) => ref
                              .read(connectionActionsProvider)
                              .setWifiBand(network, band),
                  ),
                ),
              ),
              SizedBox(height: surfaces.consoleSmallGap * 1.2),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: surfaces.consoleSmallGap,
                ),
                child: Text(
                  strings.text(
                    'Forcing a band avoids drops when the access point automatically switches between 2.4 GHz, 5 GHz and 6 GHz.',
                  ),
                  style: style.text.consoleRowDescription,
                ),
              ),
              SizedBox(height: surfaces.consoleRowGap * 1.2),
            ],

            KeyedSubtree(
              key: _itemKeys[WifiPageItem.stays],
              child: Touchable(
                target: TouchItem(
                  TouchArea.settingsRow,
                  indexOf(WifiPageItem.stays),
                ),
                child: ConsoleToggleRow(
                  label: strings.text('Stay on this access point (pin BSSID)'),
                  description: _bssidSubtitle(network, details, strings),
                  checked: network.stays,
                  focused: selectedItem == WifiPageItem.stays,
                  onTap: _isPreview
                      ? null
                      : () => ref
                            .read(connectionActionsProvider)
                            .toggleWifiStays(network),
                ),
              ),
            ),

            SizedBox(height: surfaces.consoleRowGap),

            // --- Inline collapsible MT7922 / Moonlight help box ---
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: surfaces.consoleSmallGap,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _showPinHelp = !_showPinHelp),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.help_outline_rounded,
                          size: surfaces.consoleIconSize * .82,
                          color: colors.accent,
                        ),
                        SizedBox(width: surfaces.consoleSmallGap * 1.2),
                        Flexible(
                          child: Text(
                            strings.text(
                              _showPinHelp
                                  ? 'Hide access point pinning explanation'
                                  : 'Why pin the access point on Legion Go / MT7922?',
                            ),
                            style: style.text.consoleRowDescription.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_showPinHelp) ...[
                    SizedBox(height: surfaces.consoleRowGap),
                    Container(
                      padding: surfaces.consoleCardPadding,
                      decoration: surfaces.perfCard,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.text(
                              'A network often has several access points (one per band or repeater). While gaming or streaming with Moonlight, searching for a better access point causes stutters — and can even hang some Wi-Fi chips (MT7922) until a reboot.',
                            ),
                            style: style.text.consoleRowDescription.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          SizedBox(height: surfaces.consoleSmallGap * 1.2),
                          Text(
                            strings.text(
                              'Turn this option off if you move to another room or change routers.',
                            ),
                            style: style.text.consoleRowDescription,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // --- Section: Live link telemetry table ---
            if (telemetryRows.isNotEmpty) ...[
              SizedBox(height: surfaces.consoleSectionGap),
              const Rule(),
              SizedBox(height: surfaces.consoleSectionGap),
              ConsoleSectionLabel(strings.text('Link information')),
              SizedBox(height: surfaces.consoleRowGap),
              ConsoleCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (idx, row) in telemetryRows.indexed) ...[
                      if (idx > 0) const Rule(),
                      _TelemetryRowTile(
                        row: row,
                        itemKey: row.item == null ? null : _itemKeys[row.item],
                        rowIndex: row.item == null ? null : indexOf(row.item!),
                        selected: row.item != null && selectedItem == row.item,
                      ),
                    ],
                  ],
                ),
              ),
            ],

            // --- Section: Maintenance actions ---
            SizedBox(height: surfaces.consoleSectionGap),
            const Rule(),
            SizedBox(height: surfaces.consoleSectionGap),
            ConsoleSectionLabel(strings.text('Maintenance')),
            SizedBox(height: surfaces.consoleRowGap),
            ConsoleToggleRow(
              label: strings.text('Auto-connect'),
              description: strings.text(
                'Automatically reconnects whenever this network is in range',
              ),
              checked: _autoConnect,
              onTap: () => setState(() => _autoConnect = !_autoConnect),
            ),
            SizedBox(height: surfaces.consoleRowGap),
            ConsoleActionRow(
              icon: Icons.refresh_rounded,
              label: strings.text('Reassociate on selected band'),
              description: strings.text(
                'Forces a new radio association on the selected band',
              ),
              onTap: _isPreview
                  ? null
                  : () =>
                        ref.read(connectionActionsProvider).toggleWifi(network),
            ),
            if (items.contains(WifiPageItem.forget)) ...[
              SizedBox(height: surfaces.consoleRowGap),
              KeyedSubtree(
                key: _itemKeys[WifiPageItem.forget],
                child: Touchable(
                  target: TouchItem(
                    TouchArea.settingsRow,
                    indexOf(WifiPageItem.forget),
                  ),
                  child: ConsoleActionRow(
                    icon: Icons.delete_outline_rounded,
                    label: strings.text('Forget this network'),
                    description: strings.text(
                      'Deletes the password, preferred band and pinned access point',
                    ),
                    destructive: true,
                    focused: selectedItem == WifiPageItem.forget,
                    onTap: _isPreview
                        ? null
                        : () => ref
                              .read(modalProvider.notifier)
                              .show(
                                RemoveConfirmState(
                                  RemoveTarget.wifiNetwork,
                                  network.ssid,
                                  name: network.ssid,
                                ),
                              ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WifiBadge extends StatelessWidget {
  const _WifiBadge({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final size = style.settings.thumbnailSize * .78;
    return Container(
      width: size,
      height: size,
      decoration: active
          ? surfaces.consoleCardActive(
              focused: false,
              borderRadius: style.radii.borderSm,
            )
          : surfaces.consoleCoverFallback.copyWith(
              borderRadius: style.radii.borderSm,
            ),
      child: Icon(
        Icons.wifi_rounded,
        size: surfaces.consoleIconSize,
        color: active ? colors.accent : colors.textSecondary,
      ),
    );
  }
}

typedef _TelemetryRow = ({
  WifiPageItem? item,
  String label,
  String value,
  bool mono,
});

List<_TelemetryRow> _buildTelemetryRows(WifiPage page, AppStrings strings) {
  final details = page.details;
  final network = page.network;
  return [
    if (details.signalPercent case final pct?)
      (
        item: WifiPageItem.signal,
        label: strings.isFrench ? 'Force du signal' : 'Signal strength',
        value: '$pct %',
        mono: true,
      ),
    if (details.frequencyMhz case final mhz?)
      (
        item: WifiPageItem.frequency,
        label: strings.text('Band & channel'),
        value: [
          if (details.band case final band?) strings.text(band.label),
          if (details.channel case final ch?) strings.wifiChannel(ch),
          '$mhz MHz',
        ].join(' · '),
        mono: true,
      ),
    if (details.speedMbps case final speed?)
      (
        item: WifiPageItem.speed,
        label: strings.isFrench ? 'Débit de liaison' : 'Link speed',
        value: strings.isFrench ? '$speed Mbit/s' : '$speed Mbps',
        mono: true,
      ),
    if (details.protection case final protection?)
      (
        item: WifiPageItem.security,
        label: strings.text('Security'),
        value: strings.text(protection.label),
        mono: false,
      ),
    if (details.address case final address?)
      (
        item: WifiPageItem.address,
        label: strings.text('IPv4 address'),
        value: address,
        mono: true,
      ),
    if (details.gateway case final gateway?)
      (
        item: WifiPageItem.gateway,
        label: strings.text('Gateway'),
        value: gateway,
        mono: true,
      ),
    if (details.dns.isNotEmpty)
      (
        item: WifiPageItem.dns,
        label: strings.text('DNS servers'),
        value: details.dns.join(', '),
        mono: true,
      ),
    if (details.hardwareAddress case final mac?)
      (
        item: null,
        label: strings.text('Access point (BSSID)'),
        value: '$mac · ${strings.text(network.stays ? 'Pinned' : 'Auto')}',
        mono: true,
      ),
    if (details.hardwareAddress case final mac?)
      (
        item: WifiPageItem.hardwareAddress,
        label: strings.text('MAC address'),
        value: mac,
        mono: true,
      ),
  ];
}

String _bssidSubtitle(
  WifiNetwork network,
  WifiDetails details,
  AppStrings strings,
) {
  final mac = details.hardwareAddress;
  if (network.stays) {
    return mac != null
        ? (strings.isFrench
              ? 'Figé sur $mac · aucune recherche d’autre borne'
              : 'Pinned to $mac · no roaming to other access points')
        : strings.text(
            'Pinned access point · no roaming to other access points',
          );
  }
  return mac != null
      ? (strings.isFrench
            ? 'BSSID actuel $mac · peut basculer vers un répéteur'
            : 'Current BSSID $mac · may switch to a repeater')
      : strings.text('May automatically switch to another access point');
}

class _TelemetryRowTile extends StatelessWidget {
  const _TelemetryRowTile({
    required this.row,
    required this.selected,
    this.itemKey,
    this.rowIndex,
  });

  final _TelemetryRow row;
  final bool selected;
  final GlobalKey? itemKey;
  final int? rowIndex;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;

    Widget content = Container(
      padding: surfaces.consoleCardPadding,
      decoration: selected
          ? surfaces.consoleCard(
              focused: true,
              borderRadius: style.radii.borderSm,
            )
          : null,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(row.label, style: style.text.consoleRowDescription),
          SizedBox(width: surfaces.consoleInlineGap * 1.5),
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
                  : style.text.consoleRowDescription.copyWith(
                      color: colors.rowLabel,
                    ),
            ),
          ),
        ],
      ),
    );

    if (rowIndex != null && rowIndex! >= 0) {
      content = Touchable(
        target: TouchItem(TouchArea.settingsRow, rowIndex!),
        child: content,
      );
    }
    if (itemKey != null) {
      content = KeyedSubtree(key: itemKey, child: content);
    }
    return content;
  }
}
