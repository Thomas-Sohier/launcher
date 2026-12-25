import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_actions.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';

/// Route shell for controller and Bluetooth management.
class ControllersContainer extends ConsumerWidget {
  const ControllersContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detectedDevices = ref.watch(controllersDevicesProvider);
    final bluetoothState = ref.watch(bluetoothStateProvider);
    final navigation = ref.watch(controllersNavigationProvider);
    final error = ref.watch(controllersErrorProvider);
    final batteries = ref.watch(controllerBatteriesByDeviceProvider);
    final unmatchedBatteries = ref.watch(unmatchedControllerBatteriesProvider);
    final bluetooth = ref.read(bluetoothActionsProvider);
    final strings = ref.watch(stringsProvider);

    return LauncherRouteScaffold(
      body: ControllersPage(
        devices: detectedDevices,
        bluetoothState: bluetoothState,
        selectedIndex: navigation.selectedIndex,
        batteries: batteries,
        unmatchedBatteries: unmatchedBatteries,
        onSelect: ref.read(controllersNavigationProvider.notifier).select,
        onPowerOnBluetooth: bluetooth.powerOn,
        onToggleScan: bluetooth.toggleScan,
        onPairAndConnect: bluetooth.pair,
        onConnect: bluetooth.connect,
        onDisconnect: bluetooth.disconnect,
        onForget: bluetooth.forget,
        errorMessage: error == null ? null : _errorMessage(strings, error),
      ),
    );
  }
}

String _errorMessage(AppStrings strings, ControllersError error) {
  final headline = strings.text(switch (error.kind) {
    ControllersErrorKind.accessDenied =>
      'Controller access denied. Add your user to the "input" group, then log in again.',
    ControllersErrorKind.deviceGone =>
      'The controller device disappeared or its driver is unavailable.',
    ControllersErrorKind.device =>
      'Input device error. Check the controller driver (xpadneo on Linux).',
  });
  return '$headline\n${error.detail}';
}
