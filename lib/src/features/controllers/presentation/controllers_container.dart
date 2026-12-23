import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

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
    final bluetooth = ref.read(bluetoothPortProvider);
    final strings = ref.watch(stringsProvider);

    void runBluetooth(Future<void> Function() action) {
      unawaited(
        action().catchError((Object err) {
          final message = err is BluetoothException
              ? strings.text(err.messageKey)
              : strings.text('Bluetooth error');
          ref
              .read(toastProvider.notifier)
              .show(message, severity: ToastSeverity.error);
        }),
      );
    }

    return LauncherRouteScaffold(
      body: ControllersPage(
        devices: detectedDevices,
        bluetoothState: bluetoothState,
        selectedIndex: navigation.selectedIndex,
        batteries: batteries,
        unmatchedBatteries: unmatchedBatteries,
        onSelect: ref.read(controllersNavigationProvider.notifier).select,
        onPowerOnBluetooth: () =>
            runBluetooth(() => bluetooth.setPowered(powered: true)),
        onToggleScan: () {
          final current = ref.read(bluetoothStateProvider);
          final scanning = current is BluetoothReady && current.scanning;
          runBluetooth(
            scanning ? bluetooth.stopDiscovery : bluetooth.startDiscovery,
          );
        },
        onPairAndConnect: (address) =>
            runBluetooth(() => bluetooth.pairAndConnect(address)),
        onConnect: (address) => runBluetooth(() => bluetooth.connect(address)),
        onDisconnect: (address) =>
            runBluetooth(() => bluetooth.disconnect(address)),
        onForget: (address) => runBluetooth(() => bluetooth.remove(address)),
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
