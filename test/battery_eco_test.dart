import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/battery_eco_controller.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/osd_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';
import 'package:switch_launcher/src/shared/notifications/native_osd_port.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

const _eco = Settings(
  eco: BatteryEcoSettings(thresholdPercent: 15, tdpWatts: 10),
);
const _ecoOff = Settings(eco: BatteryEcoSettings(enabled: false));

final _settingsState = StateProvider<Settings>((_) => _eco);
final _inGameState = StateProvider<bool>((_) => true);

class _Battery implements BatteryPort {
  _Battery() {
    addTearDown(closeSinks);
  }

  Future<void> closeSinks() => events.close();

  final events = StreamController<BatteryStatus?>.broadcast(sync: true);

  @override
  Stream<BatteryStatus?> watch() => events.stream;

  @override
  Future<void> dispose() async {}
}

class _Osd implements NativeOsdPort {
  final messages = <String>[];
  bool available = false;
  bool accept = true;

  @override
  bool get isAvailable => available;

  @override
  Future<bool> showLevel(
    LevelKind kind,
    double value, {
    Duration duration = kDefaultLevelOsdDuration,
  }) async => accept;

  @override
  Future<bool> showBatteryAlert(
    String message, {
    required int percent,
    required bool critical,
    Duration duration = kDefaultBatteryAlertDuration,
  }) async {
    messages.add(message);
    return accept;
  }
}

class _Window implements GuideWindowPlatform {
  final calls = <String>[];

  @override
  Future<int> create() async {
    calls.add('create');
    return 1;
  }

  @override
  Future<void> show() async => calls.add('show');

  @override
  Future<void> showNotice() async => calls.add('notice');

  @override
  Future<void> hide() async => calls.add('hide');
}

class _Light extends UnsupportedQuickSettings {
  _Light(this.level);

  double level;
  bool fails = false;
  final written = <double>[];

  @override
  Future<double?> readBrightness() async => level;

  @override
  Future<void> setBrightness(double value) async {
    if (fails) return super.setBrightness(value);
    written.add(value);
    level = value;
  }
}

class _RecordingApplier extends PerfProfileApplier {
  _RecordingApplier()
    : super(
        profiles: () async => PerfProfiles.empty,
        display: const UnsupportedDisplayPerf(),
        quick: const UnsupportedQuickSettings(),
        overlay: const UnsupportedPerfOverlay(),
      );

  final calls = <String>[];

  @override
  Future<List<PerfField>> applyEcoCap({
    required int tdpWatts,
    required int fpsLimit,
    int refreshRate = 60,
  }) async {
    calls.add('apply:$tdpWatts:$fpsLimit:$refreshRate');
    return const [];
  }

  @override
  Future<List<PerfField>> clearEcoCap() async {
    calls.add('clear');
    return const [];
  }
}

BatteryStatus _at(
  int percent, [
  BatteryCharge charge = BatteryCharge.discharging,
]) => BatteryStatus(percent: percent, charge: charge);

void main() {
  (ProviderContainer, _Battery, _RecordingApplier, _Osd) setUpEco({
    Settings settings = _eco,
    bool inGame = true,
    QuickSettingsPort quick = const UnsupportedQuickSettings(),
    String language = 'en',
    _Window? window,
  }) {
    final battery = _Battery();
    final applier = _RecordingApplier();
    final osd = _Osd();
    final container = ProviderContainer(
      overrides: [
        batteryPortProvider.overrideWithValue(battery),
        perfProfileApplierProvider.overrideWithValue(applier),
        quickSettingsPortProvider.overrideWithValue(quick),
        nativeOsdPortProvider.overrideWithValue(osd),
        guideWindowPlatformProvider.overrideWithValue(window ?? _Window()),
        settingsProvider.overrideWith((ref) => ref.watch(_settingsState)),
        applicationOnScreenProvider.overrideWith(
          (ref) => ref.watch(_inGameState),
        ),
        stringsProvider.overrideWithValue(AppStrings(language)),
      ],
    );
    addTearDown(container.dispose);
    container.read(_settingsState.notifier).state = settings;
    container.read(_inGameState.notifier).state = inGame;
    container.listen(batteryEcoStateProvider, (_, _) {});
    container.listen(toastProvider, (_, _) {});
    return (container, battery, applier, osd);
  }

  test(
    'activates at threshold, stays active in hysteresis band, clears at +3%',
    () {
      final (container, battery, applier, _) = setUpEco();

      expect(
        container.read(batteryEcoStateProvider),
        const BatteryEcoInactive(),
      );

      battery.events.add(_at(16));
      expect(
        container.read(batteryEcoStateProvider),
        const BatteryEcoInactive(),
      );
      expect(applier.calls, isEmpty);

      battery.events.add(_at(15));
      expect(
        container.read(batteryEcoStateProvider),
        const BatteryEcoActive(tdpWatts: 10, fpsLimit: 30, refreshRate: 60),
      );
      expect(applier.calls, ['apply:10:30:60']);
      expect(
        container.read(toastProvider)?.message,
        'Eco mode on · 10 W · 30 FPS',
      );

      // Hysteresis: 16% and 17% stay active.
      battery.events.add(_at(17));
      expect(
        container.read(batteryEcoStateProvider),
        const BatteryEcoActive(tdpWatts: 10, fpsLimit: 30, refreshRate: 60),
      );
      expect(applier.calls, ['apply:10:30:60']);

      // Reaching threshold + 3 (18%) deactivates.
      battery.events.add(_at(18));
      expect(
        container.read(batteryEcoStateProvider),
        const BatteryEcoInactive(),
      );
      expect(applier.calls, ['apply:10:30:60', 'clear']);
      expect(container.read(toastProvider)?.message, 'Eco mode off');
    },
  );

  test('plugging in lifts the cap, unplugging puts it back', () {
    final (container, battery, applier, _) = setUpEco();

    battery.events.add(_at(14));
    battery.events.add(_at(10, BatteryCharge.charging));
    expect(container.read(batteryEcoStateProvider), const BatteryEcoInactive());

    applier.calls.clear();
    battery.events.add(_at(12));
    expect(container.read(batteryEcoStateProvider), isA<BatteryEcoActive>());
    expect(applier.calls, ['apply:10:30:60']);
  });

  test('disabling setting clears active eco mode', () {
    final (container, battery, applier, _) = setUpEco();

    battery.events.add(_at(12));
    expect(container.read(batteryEcoStateProvider), isA<BatteryEcoActive>());

    container.read(_settingsState.notifier).state = _ecoOff;
    expect(container.read(batteryEcoStateProvider), const BatteryEcoInactive());
    expect(applier.calls, ['apply:10:30:60', 'clear']);
  });

  test('does nothing when disabled', () {
    final (container, battery, applier, _) = setUpEco(settings: _ecoOff);

    battery.events.add(_at(5));
    expect(container.read(batteryEcoStateProvider), const BatteryEcoInactive());
    expect(applier.calls, isEmpty);
  });

  test('re-applies updated cap when eco settings change while active', () {
    final (container, battery, applier, _) = setUpEco();

    battery.events.add(_at(12));
    expect(applier.calls, ['apply:10:30:60']);

    container.read(_settingsState.notifier).state = const Settings(
      eco: BatteryEcoSettings(thresholdPercent: 15, fpsLimit: 40),
    );
    expect(
      container.read(batteryEcoStateProvider),
      const BatteryEcoActive(tdpWatts: 8, fpsLimit: 40, refreshRate: 60),
    );
    expect(applier.calls, ['apply:10:30:60', 'apply:8:40:60']);
  });

  test('in game without OSD, the notice comes up over the game', () {
    fakeAsync((async) {
      final window = _Window();
      final (container, battery, _, osd) = setUpEco(window: window);

      battery.events.add(_at(12));
      async.elapse(const Duration(milliseconds: 1));
      expect(osd.messages, isEmpty);
      expect(
        container.read(toastProvider)?.message,
        'Eco mode on · 10 W · 30 FPS',
      );
      expect(window.calls, ['create', 'notice']);

      // Newer news of the same subject replaces the notice at once.
      battery.events.add(_at(12, BatteryCharge.charging));
      expect(container.read(toastProvider)?.message, 'Eco mode off');

      async.elapse(const Duration(seconds: 5));
      expect(window.calls.last, 'hide');
      expect(window.calls.where((c) => c == 'hide'), hasLength(1));
      container.dispose();
    });
  });

  test('uses native OSD in game when available and French messages', () async {
    final (container, battery, _, osd) = setUpEco(language: 'fr');
    osd.available = true;

    battery.events.add(_at(12));
    expect(osd.messages, ['Mode éco activé · 10 W · 30 FPS']);

    battery.events.add(_at(12, BatteryCharge.charging));
    expect(osd.messages, [
      'Mode éco activé · 10 W · 30 FPS',
      'Mode éco désactivé',
    ]);
  });

  group('brightness', () {
    Future<(ProviderContainer, _Battery, _Light)> open(double level) async {
      final light = _Light(level);
      final (container, battery, _, _) = setUpEco(quick: light);
      return (container, battery, light);
    }

    test('comes down with eco mode, back once plugged in', () async {
      final (_, battery, light) = await open(.8);
      battery.events.add(_at(12));
      await pumpEventQueue();
      expect(light.level, .5);
      battery.events.add(_at(11));
      await pumpEventQueue();
      battery.events.add(_at(12, BatteryCharge.charging));
      await pumpEventQueue();
      expect(light.written, [.5, .8]);
    });

    test('never goes up', () async {
      final (_, battery, light) = await open(.3);
      battery.events
        ..add(_at(12))
        ..add(_at(12, BatteryCharge.charging));
      await pumpEventQueue();
      expect(light.written, isEmpty);
    });

    test('a level set by hand meanwhile is kept', () async {
      final (_, battery, light) = await open(.8);
      battery.events.add(_at(12));
      await pumpEventQueue();
      light.level = .7;
      battery.events
        ..add(_at(11))
        ..add(_at(12, BatteryCharge.charging));
      await pumpEventQueue();
      expect(light.level, .7);
      expect(light.written, [.5]);
    });

    test('a new cap starts from the level of the player', () async {
      final (container, battery, light) = await open(.8);
      battery.events.add(_at(12));
      await pumpEventQueue();
      for (final percent in [30, 100]) {
        container.read(_settingsState.notifier).state = Settings(
          eco: _eco.eco.copyWith(brightnessPercent: percent),
        );
        await pumpEventQueue();
      }
      expect(light.written, [.5, .3, .8]);
    });

    test('a refusal does not stop eco mode', () async {
      final (container, battery, light) = await open(.8);
      light.fails = true;
      battery.events.add(_at(12));
      await pumpEventQueue();
      expect(container.read(batteryEcoStateProvider), isA<BatteryEcoActive>());
    });
  });
}
