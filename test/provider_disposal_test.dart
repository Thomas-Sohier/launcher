// A permanent provider must not keep a port's stream followed once nobody
// listens to it.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';

class _Network implements NetworkPort {
  _Network() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => controller.close();

  final controller = StreamController<NetworkStatus>.broadcast();

  @override
  Stream<NetworkStatus> watch() => controller.stream;
}

class _Batteries implements ControllerBatteryPort {
  _Batteries() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => controller.close();

  final controller = StreamController<List<ControllerBattery>>.broadcast();

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) =>
      controller.stream;
}

void main() {
  Future<void> follows(
    ProviderListenable<Object?> provider,
    bool Function(_Network, _Batteries) followed,
  ) async {
    final network = _Network();
    final batteries = _Batteries();
    final container = ProviderContainer(
      overrides: [
        networkPortProvider.overrideWithValue(network),
        controllerBatteryPortProvider.overrideWithValue(batteries),
        connectedGamepadsProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(container.dispose);

    final subscription = container.listen(provider, (_, _) {});
    await pumpEventQueue();
    expect(followed(network, batteries), isTrue);

    subscription.close();
    await container.pump();
    await pumpEventQueue();
    expect(followed(network, batteries), isFalse);
  }

  test('settings view releases the network', () async {
    await follows(settingsViewProvider, (n, _) => n.controller.hasListener);
  });

  test('batteries by device release the controllers', () async {
    await follows(
      controllerBatteriesByDeviceProvider,
      (_, b) => b.controller.hasListener,
    );
  });

  test('weakest battery releases the controllers', () async {
    await follows(
      weakestControllerBatteryProvider,
      (_, b) => b.controller.hasListener,
    );
  });
}
