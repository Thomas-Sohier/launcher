// Isolated status bar items (docs/archive/arch/08, R2): a battery or network change
// rebuilds only its own slot, never the clock, the avatar or the others.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';

class _Battery extends BatteryStatusNotifier {
  @override
  BatteryStatus? build() => const BatteryStatus(percent: 80);
  void set(BatteryStatus? next) => state = next;
}

class _Network extends NetworkStatusNotifier {
  @override
  NetworkStatus build() => const NetworkWired();
  void set(NetworkStatus next) => state = next;
}

class _Controllers extends ControllerBatteriesNotifier {
  @override
  List<ControllerBattery> build() => const [
    ControllerBattery(name: 'Pad', percent: 50),
  ];
  void set(List<ControllerBattery> next) => state = next;
}

const _slots = {'ActiveNetwork', '_OwnBatterySlot', '_ControllerBatteriesSlot'};
const _watched = {..._slots, '_MinuteTicker', '_UserAvatar', 'StatusBar'};

void main() {
  testWidgets('each status item rebuilds alone', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final battery = _Battery();
    final network = _Network();
    final controllers = _Controllers();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(const Settings()),
        sectionsProvider.overrideWithValue(const []),
        batteryStatusProvider.overrideWith(() => battery),
        networkStatusProvider.overrideWith(() => network),
        controllerBatteriesProvider.overrideWith(() => controllers),
        assetsRootProvider.overrideWithValue('/unused'),
        appControllerProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    await tester.pumpAndSettle();

    Future<List<String>> rebuiltBy(void Function() change) async {
      final rebuilt = <String>[];
      debugOnRebuildDirtyWidget = (element, _) {
        final type = element.widget.runtimeType.toString();
        if (_watched.contains(type)) rebuilt.add(type);
      };
      change();
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      return rebuilt;
    }

    addTearDown(() => debugOnRebuildDirtyWidget = null);

    expect(
      await rebuiltBy(() => battery.set(const BatteryStatus(percent: 79))),
      ['_OwnBatterySlot'],
    );
    expect(
      await rebuiltBy(() => network.set(const NetworkWireless(signal: 40))),
      ['ActiveNetwork'],
    );
    expect(
      await rebuiltBy(
        () => controllers.set(const [
          ControllerBattery(name: 'Pad', percent: 40),
        ]),
      ),
      ['_ControllerBatteriesSlot'],
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a battery that disappears leaves its slot empty', (
    tester,
  ) async {
    final battery = _Battery();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(
          const Settings(
            statusBar: StatusBarSettings(
              showClock: false,
              showNetwork: false,
              showControllerBattery: false,
            ),
          ),
        ),
        sectionsProvider.overrideWithValue(const []),
        batteryStatusProvider.overrideWith(() => battery),
        assetsRootProvider.overrideWithValue('/unused'),
        appControllerProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('80 %'), findsOneWidget);
    final capsule = find.descendant(
      of: find.byType(StatusBar),
      matching: find.byType(FittedBox),
    );
    expect(tester.getSize(capsule).isEmpty, isFalse);
    battery.set(null);
    await tester.pump();
    expect(find.text('80 %'), findsNothing);
    expect(tester.getSize(capsule), Size.zero);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
