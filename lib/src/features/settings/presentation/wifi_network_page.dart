// Settings › Connections › a saved network: its link, the band and access point
// it keeps to, the readings of the link, then how to join or forget it. One
// row per [WifiPageItem], in the same order.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_widgets.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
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
    if (item == null || rowIndex <= 1) {
      _scrollController.scrollTo(0, motion: motion);
      return;
    }
    final target = _itemKeys[item]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .35,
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

    final surfaces = context.style.surfaces;
    final style = context.style.connections;
    final strings = context.launcher.strings;
    final network = page.network;
    final items = page.items;
    final sectionGap = SizedBox(height: surfaces.consoleSectionGap);
    final rowGap = SizedBox(height: surfaces.consoleRowGap);
    final controlGap = SizedBox(height: style.controlGap);
    final divider = [sectionGap, const Rule(), sectionGap];

    Widget row(WifiPageItem item, Widget Function({bool focused}) builder) {
      final index = items.indexOf(item);
      return KeyedSubtree(
        key: _itemKeys[item],
        child: Touchable(
          target: TouchItem(TouchArea.settingsRow, index),
          child: builder(focused: rowIndex == index),
        ),
      );
    }

    final readings = items.where((item) => item.isReading).toList();
    final unavailable = page.unavailable(WifiPageItem.reconnect);
    return LauncherScrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        key: PageStorageKey('settings-wifi-${widget.ssid}'),
        controller: _scrollController,
        padding: context.style.settings.contentPadding,
        child: SettingsColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConsoleCategoryHeading(
                icon: LucideIcons.wifi,
                title: strings.text('Connections'),
                subtitle: settingsCategorySubtitle('Connections'),
              ),
              _WayBack(network),
              sectionGap,
              row(
                WifiPageItem.link,
                ({focused = false}) => _Summary(page, focused: focused),
              ),
              sectionGap,
              ConsoleSectionLabel(
                strings.text('Gaming stability and radio band'),
              ),
              controlGap,
              if (items.contains(WifiPageItem.band)) ...[
                row(
                  WifiPageItem.band,
                  ({focused = false}) => _BandChoice(
                    page,
                    focused: focused,
                    onChanged: widget.fixedPage != null
                        ? null
                        : (band) => ref
                              .read(modalProvider.notifier)
                              .show(WifiBandState(network, band)),
                  ),
                ),
                controlGap,
                Padding(
                  padding: style.noteInset,
                  child: Text(
                    strings.text(
                      'Forcing a band avoids drops when the access point automatically switches between 2.4 GHz, 5 GHz and 6 GHz.',
                    ),
                    style: style.note,
                  ),
                ),
                controlGap,
              ],
              row(
                WifiPageItem.stays,
                ({focused = false}) => ConsoleToggleRow(
                  label: strings.text('Stay on this access point (pin BSSID)'),
                  description: network.stays
                      ? strings.accessPointKept(page.details.accessPoint)
                      : strings.accessPointFree(page.details.accessPoint),
                  checked: network.stays,
                  focused: focused,
                ),
              ),
              controlGap,
              Padding(
                padding: style.noteInset,
                child: row(
                  WifiPageItem.help,
                  ({focused = false}) =>
                      _Help(open: page.helpOpen, focused: focused),
                ),
              ),
              if (readings.isNotEmpty) ...[
                ...divider,
                ConsoleSectionLabel(strings.text('Link information')),
                rowGap,
                DecoratedBox(
                  decoration: style.tableCard(focused: false),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, item) in readings.indexed)
                        row(item, ({focused = false}) {
                          final (label, value) = _reading(item, page, strings);
                          return ReadingLine(
                            label: label,
                            value: value,
                            figure: item != WifiPageItem.security,
                            first: index == 0,
                            last: index == readings.length - 1,
                            focused: focused,
                          );
                        }),
                    ],
                  ),
                ),
              ],
              ...divider,
              row(
                WifiPageItem.autoConnect,
                ({focused = false}) => ConsoleToggleRow(
                  label: strings.text('Auto-connect'),
                  description: strings.text(
                    'Automatically reconnects whenever this network is in range',
                  ),
                  checked: network.autoConnect,
                  focused: focused,
                ),
              ),
              rowGap,
              row(
                WifiPageItem.reconnect,
                ({focused = false}) => ConsoleActionRow(
                  icon: LucideIcons.refreshCw,
                  label: strings.text('Reassociate on selected band'),
                  description: strings.text(
                    'Forces a new radio association on the selected band',
                  ),
                  focused: focused,
                  disabledReason: unavailable == null
                      ? null
                      : strings.text(unavailable),
                ),
              ),
              rowGap,
              row(
                WifiPageItem.forget,
                ({focused = false}) => ConsoleActionRow(
                  icon: LucideIcons.trash2,
                  label: strings.text('Forget this network'),
                  description: strings.text(
                    'Deletes the password, preferred band and pinned access point',
                  ),
                  destructive: true,
                  focused: focused,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(String, String) _reading(
  WifiPageItem item,
  WifiPage page,
  AppStrings strings,
) {
  final details = page.details;
  return switch (item) {
    WifiPageItem.signal => (
      strings.text('Signal strength'),
      '${details.signalPercent} %',
    ),
    WifiPageItem.frequency => (
      strings.text('Active frequency'),
      [
        if (details.band case final band?) strings.text(band.label),
        if (details.channel case final channel?) strings.wifiChannel(channel),
        '${details.frequencyMhz} MHz',
      ].join(' · '),
    ),
    WifiPageItem.speed => (
      strings.text('Link speed'),
      strings.linkSpeed(details.speedMbps ?? 0),
    ),
    WifiPageItem.security => (
      strings.text('Security'),
      strings.text(details.protection?.label ?? 'Unknown'),
    ),
    WifiPageItem.address => (strings.text('IP address'), details.address ?? ''),
    WifiPageItem.gateway => (strings.text('Gateway'), details.gateway ?? ''),
    WifiPageItem.dns => (strings.text('DNS servers'), details.dns.join(', ')),
    WifiPageItem.accessPoint => (
      strings.text('Access point (BSSID)'),
      '${details.accessPoint} · '
          '${strings.text(page.network.stays ? 'Pinned' : 'Auto')}',
    ),
    WifiPageItem.hardwareAddress => (
      strings.text('MAC address'),
      details.hardwareAddress ?? '',
    ),
    _ => ('', ''),
  };
}

/// `← Connections / name`, and the state of the link. Touching it is **B**.
class _WayBack extends StatelessWidget {
  const _WayBack(this.network);

  final WifiNetwork network;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final connections = style.connections;
    final strings = context.launcher.strings;
    final linked = network.link != ConnectionLink.disconnected;
    return Row(
      children: [
        Touchable(
          target: const TouchKey(NavKey.b),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.arrowLeft,
                size: connections.backIconSize,
                color: style.colors.textSecondary,
              ),
              SizedBox(width: connections.metaIconGap),
              Text(
                strings.text('Connections'),
                style: style.text.breadcrumbParent,
              ),
            ],
          ),
        ),
        SizedBox(width: connections.titleGap),
        Text('/', style: connections.dot),
        SizedBox(width: connections.titleGap),
        Expanded(
          child: Text(
            network.ssid,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.breadcrumbCurrent,
          ),
        ),
        SizedBox(width: connections.columnGap),
        Text(
          strings.connectionLink(network.link) ?? strings.text('Saved'),
          style: connections.status.copyWith(
            color: linked ? null : style.colors.muted,
          ),
        ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.page, {required this.focused});

  final WifiPage page;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final connections = style.connections;
    final strings = context.launcher.strings;
    final network = page.network;
    final linked = network.link != ConnectionLink.disconnected;
    return Container(
      padding: connections.summaryPadding,
      decoration: connections.summaryCard(focused: focused),
      child: Row(
        children: [
          Container(
            width: connections.summaryBadgeSize,
            height: connections.summaryBadgeSize,
            decoration: connections.summaryBadge(active: linked),
            child: Icon(
              LucideIcons.wifi,
              size: connections.summaryIconSize,
              color: linked ? style.colors.accent : style.colors.textSecondary,
            ),
          ),
          SizedBox(width: connections.columnGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  network.ssid,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleHeaderTitle,
                ),
                DottedLine([
                  Text(
                    strings.text((page.details.band ?? network.band).label),
                    style: connections.summaryFigure,
                  ),
                  if (page.details.speedMbps case final speed?)
                    Text(
                      strings.linkSpeed(speed),
                      style: connections.summaryFigure,
                    ),
                  Text(
                    strings.text(network.stays ? 'Pinned AP' : 'Auto roaming'),
                    style: connections.summaryMeta,
                  ),
                ]),
              ],
            ),
          ),
          SizedBox(width: connections.tableGap),
          Container(
            padding: connections.linkButtonPadding,
            decoration: connections.linkButton(connected: linked),
            child: Text(
              strings.text(linked ? 'Disconnect' : 'Connect'),
              style: connections.linkButtonLabel(connected: linked),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bands of the network; choosing one opens the confirmation, since it
/// cuts the link.
class _BandChoice extends StatelessWidget {
  const _BandChoice(
    this.page, {
    required this.focused,
    required this.onChanged,
  });

  final WifiPage page;
  final bool focused;
  final ValueChanged<WifiBand>? onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final band = page.network.band;
    final inUse = page.details.band;
    String name(WifiBand band) => band == WifiBand.automatic
        ? strings.text('Auto')
        : strings.text(band.label);
    return ConsoleSegmentedControl<WifiBand>(
      label: band == WifiBand.automatic
          ? strings.bandFree(inUse == null ? null : name(inUse))
          : strings.bandForced(name(band)),
      valueLabel: name(band),
      options: [
        for (final choice in page.network.bandChoices)
          ConsoleSegmentedOption(value: choice, label: name(choice)),
      ],
      value: band,
      focused: focused,
      onChanged: onChanged,
    );
  }
}

/// Why to stay on one access point: a link, and its text once unfolded.
class _Help extends StatelessWidget {
  const _Help({required this.open, required this.focused});

  final bool open;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    final strings = context.launcher.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: style.helpLinkPadding,
          decoration: style.helpLink(focused: focused),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.circleQuestionMark,
                size: style.backIconSize,
                color: context.style.colors.accent,
              ),
              SizedBox(width: style.metaGap),
              Flexible(
                child: Text(
                  strings.text(
                    open
                        ? 'Hide access point pinning explanation'
                        : 'Why pin the access point on Legion Go / MT7922?',
                  ),
                  style: style.helpLabel,
                ),
              ),
            ],
          ),
        ),
        if (open) ...[
          SizedBox(height: style.helpGap),
          Container(
            padding: style.linePadding,
            decoration: style.helpBox,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.text(
                    'A network often has several access points (one per band or repeater). While gaming or streaming with Moonlight, searching for a better access point causes stutters — and can even hang some Wi-Fi chips (MT7922) until a reboot.',
                  ),
                  style: style.helpText,
                ),
                SizedBox(height: style.metaGap),
                Text(
                  strings.text(
                    'Turn this option off if you move to another room or change routers.',
                  ),
                  style: style.helpNote,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
