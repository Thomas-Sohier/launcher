// Settings › Connections › Wi-Fi networks › a saved network: leaving, keeping it
// on a band or an access point, forgetting it, then what there is to know about the connection.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class WifiNetworkPage extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    if (fixedPage == null) ref.watch(wifiPageCursorProvider(ssid));
    final WifiPage? page = fixedPage ?? ref.watch(wifiPageProvider(ssid));
    // Forgotten or out of range: the navigation is on its way back.
    if (page == null) return const SizedBox.shrink();
    final items = page.items;
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-wifi-$ssid',
      heading: PageBreadcrumb(
        parent: strings.text(ConnectionList.wifi.title),
        current: ssid,
      ),
      count: items.length,
      row: (index, {required selected, required showRule}) {
        final item = items[index];
        final (:icon, :title, :value) = _describe(item, page, strings);
        return LibraryRow(
          leading: LibraryIcon(icon, accent: page.actionLabel(item) != null),
          title: title,
          subtitle: value,
          selected: selected,
          showRule: showRule,
          navigates: item == WifiPageItem.band,
          trailing: item == WifiPageItem.stays
              ? ToggleSwitch(on: page.network.stays)
              : null,
        );
      },
    );
  }
}

({IconData icon, String title, String? value}) _describe(
  WifiPageItem item,
  WifiPage page,
  AppStrings strings,
) {
  final network = page.network;
  final details = page.details;
  return switch (item) {
    WifiPageItem.link => (
      icon: network.link == ConnectionLink.disconnected
          ? Icons.wifi
          : Icons.wifi_off,
      title: strings.text(page.actionLabel(item)!),
      value: strings.connectionLink(network.link) ?? strings.text('Saved'),
    ),
    WifiPageItem.band => (
      icon: Icons.settings_input_antenna,
      title: strings.text('Band'),
      value: strings.text(network.band.label),
    ),
    WifiPageItem.stays => (
      icon: Icons.push_pin_outlined,
      title: strings.text('Stay on this access point'),
      value: strings.text('If the connection drops while you play'),
    ),
    WifiPageItem.forget => (
      icon: Icons.delete_outline,
      title: strings.text('Forget'),
      value: null,
    ),
    WifiPageItem.signal => (
      icon: Icons.signal_cellular_alt,
      title: strings.text('Signal strength'),
      value: '${details.signalPercent} %',
    ),
    WifiPageItem.frequency => (
      icon: Icons.graphic_eq,
      title: strings.text('Frequency'),
      value: [
        if (details.band case final band?) strings.text(band.label),
        if (details.channel case final channel?) strings.wifiChannel(channel),
        '${details.frequencyMhz} MHz',
      ].join(' · '),
    ),
    WifiPageItem.speed => (
      icon: Icons.speed,
      title: strings.text('Link speed'),
      value: '${details.speedMbps} Mbit/s',
    ),
    WifiPageItem.security => (
      icon: Icons.lock_outline,
      title: strings.text('Security'),
      value: strings.text(details.protection!.label),
    ),
    WifiPageItem.address => (
      icon: Icons.lan_outlined,
      title: strings.text('IP address'),
      value: details.address,
    ),
    WifiPageItem.gateway => (
      icon: Icons.router_outlined,
      title: strings.text('Gateway'),
      value: details.gateway,
    ),
    WifiPageItem.dns => (
      icon: Icons.dns_outlined,
      title: strings.text('DNS servers'),
      value: details.dns.join(', '),
    ),
    WifiPageItem.hardwareAddress => (
      icon: Icons.memory,
      title: strings.text('MAC address'),
      value: details.hardwareAddress,
    ),
  };
}
