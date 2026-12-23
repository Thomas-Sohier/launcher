import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/app/low_battery_alerts.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/application/low_battery_tracker.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

const _duration = Duration(seconds: 4);

final _gameOnScreen = StateProvider<bool>((_) => false);

class _Battery implements BatteryPort {
  _Battery() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => events.close();

  final events = StreamController<BatteryStatus?>.broadcast(sync: true);

  @override
  Stream<BatteryStatus?> watch() => events.stream;

  @override
  Future<void> dispose() async {}
}

class _Controllers implements ControllerBatteryPort {
  final periodic = <bool>[];
  StreamController<List<ControllerBattery>>? events;

  _Controllers() {
    addTearDown(closeSinks);
  }

  /// Closes the controller of the last [watch].
  Future<void> closeSinks() async => events?.close();

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) {
    this.periodic.add(periodic);
    return (events = StreamController(sync: true)).stream;
  }
}

class _Window implements GuideWindowPlatform {
  @override
  Future<bool> aboveApplicationsOnly() async => false;

  final calls = <String>[];

  @override
  Future<int> create() async {
    calls.add('create');
    return 7;
  }

  @override
  Future<void> show() async => calls.add('show');

  @override
  Future<void> showNotice() async => calls.add('notice');

  @override
  Future<void> hide() async => calls.add('hide');
}

BatteryStatus _at(int percent, [BatteryCharge? charge]) => BatteryStatus(
  percent: percent,
  charge: charge ?? BatteryCharge.discharging,
);

void main() {
  group('tracker', () {
    test('each machine threshold once per discharge', () {
      final tracker = LowBatteryTracker();
      expect(tracker.machine(null), isNull);
      expect(tracker.machine(_at(16)), isNull);
      expect(tracker.machine(_at(15)), BatteryAlertLevel.low);
      expect(tracker.machine(_at(13)), isNull);
      expect(tracker.machine(_at(5)), BatteryAlertLevel.critical);
      expect(tracker.machine(_at(4)), isNull);
      // A reading that wobbles back up does not re-arm.
      expect(tracker.machine(_at(16)), isNull);
      expect(tracker.machine(_at(15)), isNull);
      expect(tracker.machine(_at(15, BatteryCharge.charging)), isNull);
      expect(tracker.machine(_at(15)), BatteryAlertLevel.low);
    });

    test('a launch below the critical level warns once', () {
      final tracker = LowBatteryTracker();
      expect(tracker.machine(_at(3)), BatteryAlertLevel.critical);
      expect(tracker.machine(_at(10)), isNull);
    });

    test(
      'warningPercent configures low alert threshold and 0 disables all',
      () {
        final off = LowBatteryTracker();
        expect(off.machine(_at(25), warningPercent: 0), isNull);
        expect(off.machine(_at(10), warningPercent: 0), isNull);
        expect(off.machine(_at(3), warningPercent: 0), isNull);

        for (final threshold in [5, 10, 15, 20, 25]) {
          final tracker = LowBatteryTracker();
          expect(
            tracker.machine(_at(threshold + 1), warningPercent: threshold),
            isNull,
          );
          expect(
            tracker.machine(_at(threshold), warningPercent: threshold),
            threshold <= criticalBatteryPercent
                ? BatteryAlertLevel.critical
                : BatteryAlertLevel.low,
          );
          // Deduplicated on same discharge.
          expect(
            tracker.machine(_at(threshold), warningPercent: threshold),
            isNull,
          );
          if (threshold > criticalBatteryPercent) {
            expect(
              tracker.machine(
                _at(criticalBatteryPercent),
                warningPercent: threshold,
              ),
              BatteryAlertLevel.critical,
            );
          }
          // Plugging in re-arms both.
          expect(
            tracker.machine(
              _at(threshold, BatteryCharge.charging),
              warningPercent: threshold,
            ),
            isNull,
          );
          expect(
            tracker.machine(_at(threshold), warningPercent: threshold),
            threshold <= criticalBatteryPercent
                ? BatteryAlertLevel.critical
                : BatteryAlertLevel.low,
          );
        }
      },
    );

    test('each controller once until recharged', () {
      final tracker = LowBatteryTracker();
      const low = ControllerBattery(name: 'Pad', percent: 20);
      const charging = ControllerBattery(
        name: 'Pad',
        percent: 20,
        charging: true,
      );
      expect(tracker.controllers([low]), [low]);
      expect(tracker.controllers([low]), isEmpty);
      // Gone and back, still empty: no second alert.
      expect(tracker.controllers([]), isEmpty);
      expect(tracker.controllers([low]), isEmpty);
      expect(tracker.controllers([charging]), isEmpty);
      expect(tracker.controllers([low]), [low]);
      // A second pad of the same name has its own alert.
      expect(tracker.controllers([low, low]), [low]);
    });

    test('controller warningPercent configures threshold and 0 disables', () {
      const p20 = ControllerBattery(name: 'Pad', percent: 20);
      const p15 = ControllerBattery(name: 'Pad', percent: 15);
      const p5 = ControllerBattery(name: 'Pad', percent: 5);

      final off = LowBatteryTracker();
      expect(off.controllers([p20, p15, p5], warningPercent: 0), isEmpty);

      final at15 = LowBatteryTracker();
      expect(at15.controllers([p20], warningPercent: 15), isEmpty);
      expect(at15.controllers([p15], warningPercent: 15), [p15]);
      // Already alerted at 15%, stays quiet at 5%.
      expect(at15.controllers([p5], warningPercent: 15), isEmpty);
      // Charging resets so next discharge alerts again.
      expect(
        at15.controllers(const [
          ControllerBattery(name: 'Pad', percent: 15, charging: true),
        ], warningPercent: 15),
        isEmpty,
      );
      expect(at15.controllers([p15], warningPercent: 15), [p15]);
    });
  });

  testWidgets('without events or fallback, nothing is polled', (tester) async {
    var reads = 0;
    final subscription = watchState<int>(
      read: () async => ++reads,
      changes: Stream<void>.error('no netlink'),
      pollEvery: (_) => null,
      fallback: null,
    ).listen((_) {});
    await tester.pump(const Duration(hours: 1));
    expect(reads, 1);
    unawaited(subscription.cancel());
  });

  group('alerts', () {
    late _Battery battery;
    late _Controllers controllers;
    late _Window window;
    late ProviderContainer container;

    Future<void> start(WidgetTester tester, {bool inGame = false}) async {
      battery = _Battery();
      controllers = _Controllers();
      window = _Window();
      container = ProviderContainer(
        overrides: [
          batteryPortProvider.overrideWithValue(battery),
          controllerBatteryPortProvider.overrideWithValue(controllers),
          guideWindowPlatformProvider.overrideWithValue(window),
          applicationOnScreenProvider.overrideWith(
            (ref) => ref.watch(_gameOnScreen),
          ),
          stringsProvider.overrideWithValue(const AppStrings('en')),
          batteryAlertDurationProvider.overrideWithValue(_duration),
        ],
      );
      addTearDown(container.dispose);
      container.read(_gameOnScreen.notifier).state = inGame;
      container.listen(lowBatteryAlertsProvider, (_, _) {});
      // The toast's own expiry is not what is under test.
      container.listen(toastProvider, (_, _) {});
    }

    Future<void> drain(WidgetTester tester) async {
      await tester.pump(_duration);
      await tester.pump(_duration);
      await tester.pump(_duration);
      container.dispose();
    }

    testWidgets('outside a game: a toast, no window', (tester) async {
      await start(tester);
      battery.events.add(_at(14));
      await tester.pump();
      expect(container.read(toastProvider)?.message, 'Battery low: 14 %');
      expect(window.calls, isEmpty);
      await drain(tester);
      expect(window.calls, isEmpty);
    });

    testWidgets('over a game: a notice for the life of the toast', (
      tester,
    ) async {
      await start(tester, inGame: true);
      expect(window.calls, isEmpty, reason: 'no window before an alert');
      battery.events.add(_at(14));
      // The view is attached one timer tick before the window is shown.
      await tester.pump(const Duration(milliseconds: 1));
      expect(window.calls, ['create', 'notice']);
      await tester.pump(_duration);
      await tester.pump();
      expect(window.calls, ['create', 'notice', 'hide']);
      await drain(tester);
    });

    testWidgets('a menu opened meanwhile keeps its window', (tester) async {
      await start(tester, inGame: true);
      battery.events.add(_at(14));
      await tester.pump(const Duration(milliseconds: 1));
      unawaited(container.read(launcherViewsProvider.notifier).show());
      await tester.pump();
      await tester.pump(_duration);
      await tester.pump();
      expect(window.calls, ['create', 'notice', 'show']);
      expect(container.read(launcherViewsProvider).nativeGuideVisible, isTrue);
      await drain(tester);
    });

    testWidgets('a menu already open only gets the toast', (tester) async {
      await start(tester, inGame: true);
      container
          .read(modalProvider.notifier)
          .show(const QuickMenuState(selected: QuickRow.volume));
      battery.events.add(_at(14));
      await tester.pump();
      expect(container.read(toastProvider), isNotNull);
      expect(window.calls, isEmpty);
      await drain(tester);
    });

    testWidgets('controllers are not polled while the game hides the UI', (
      tester,
    ) async {
      await start(tester);
      expect(controllers.periodic, [true]);
      container.read(_gameOnScreen.notifier).state = true;
      await tester.pump(const Duration(milliseconds: 1));
      expect(controllers.periodic, [true, false]);
      controllers.events!.add(const [
        ControllerBattery(name: 'Pad', percent: 10),
      ]);
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        container.read(toastProvider)?.message,
        'Controller battery low: Pad (10 %)',
      );
      // The quick menu over the game brings the UI back.
      container
          .read(modalProvider.notifier)
          .show(const QuickMenuState(selected: QuickRow.volume));
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.read(launcherUiHiddenProvider), isFalse);
      expect(controllers.periodic.last, isTrue);
      container.read(modalProvider.notifier).hide();
      await tester.pump(const Duration(milliseconds: 1));
      expect(controllers.periodic.last, isFalse);
      await drain(tester);
    });

    testWidgets('two alerts are shown one after the other', (tester) async {
      await start(tester, inGame: true);
      battery.events.add(_at(14));
      controllers.events!.add(const [
        ControllerBattery(name: 'Pad', percent: 10),
      ]);
      await tester.pump();
      expect(container.read(toastProvider)?.message, 'Battery low: 14 %');
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(_duration);
      expect(container.read(toastProvider)?.message, contains('Pad'));
      await tester.pump(_duration);
      await tester.pump();
      expect(window.calls.last, 'hide');
      expect(window.calls.where((c) => c == 'hide'), hasLength(1));
      await drain(tester);
    });
  });
}
