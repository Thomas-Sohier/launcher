import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

class _Battery implements BatteryPort {
  const _Battery(this.status);
  final BatteryStatus? status;

  @override
  Stream<BatteryStatus?> watch() => Stream.value(status);

  @override
  Future<void> dispose() async {}
}

class _Controllers implements ControllerBatteryPort {
  const _Controllers(this.list);
  final List<ControllerBattery> list;

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) =>
      Stream.value(list);
}

void main() {
  var now = DateTime(2026, 10, 22, 15, 7, 30);

  Future<void> pump(
    WidgetTester tester, {
    BatteryStatus? battery,
    List<ControllerBattery> controllers = const [],
    String language = 'en',
  }) async {
    // Unit 1 is the 1080p reference.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          batteryPortProvider.overrideWithValue(_Battery(battery)),
          controllerBatteryPortProvider.overrideWithValue(
            _Controllers(controllers),
          ),
        ],
        child: MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: const Color(0xFF00E5FF)),
            strings: AppStrings(language),
            assetsRoot: '',
            child: ModalScope(
              builder: (context) => Center(
                child: SizedBox(
                  width: context.style.modal.sidePanelWidth,
                  child: const SystemStatusStrip(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('clock ticks on the minute, what is absent is hidden', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('15:07'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    expect(find.byIcon(Icons.sports_esports_rounded), findsNothing);
    now = DateTime(2026, 10, 22, 15, 8);
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('15:08'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('time remaining, time to full, neither when unknown', (
    tester,
  ) async {
    await pump(
      tester,
      battery: const BatteryStatus(
        percent: 64,
        remaining: Duration(hours: 2, minutes: 10),
      ),
    );
    expect(find.text('64 % · 2 h 10'), findsOneWidget);
    expect(find.byIcon(Icons.bolt), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      battery: const BatteryStatus(
        percent: 30,
        charge: BatteryCharge.charging,
        remaining: Duration(minutes: 45),
      ),
      language: 'fr',
    );
    expect(find.text('30 % · 45 min'), findsOneWidget);
    expect(find.byIcon(Icons.bolt), findsOneWidget);
    expect(
      find.bySemanticsLabel('Batterie 30 %, En charge, pleine dans 45 min'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await pump(tester, battery: const BatteryStatus(percent: 64));
    expect(find.text('64 %'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('four controllers and a long reading fit the side panel', (
    tester,
  ) async {
    await pump(
      tester,
      battery: const BatteryStatus(
        percent: 100,
        charge: BatteryCharge.charging,
        remaining: Duration(hours: 12, minutes: 59),
      ),
      controllers: [
        for (var i = 0; i < 4; i++)
          ControllerBattery(name: 'Pad $i', percent: 50, charging: true),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.sports_esports_rounded), findsNWidgets(4));
    await tester.pumpWidget(const SizedBox());
  });
}
