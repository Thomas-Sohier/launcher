// Power draw per game: one sample a minute, only on battery with the game on
// screen, averaged per power limit.

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/application/linux_battery.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/monitor/application/system_monitor_port.dart';
import 'package:switch_launcher/src/features/monitor/models/system_telemetry.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

class _Battery implements BatteryPort {
  BatteryStatus? status = _draining(20);
  final _changes = StreamController<BatteryStatus?>.broadcast();

  int listeners = 0;

  void become(BatteryStatus? next) => _changes.add(status = next);

  @override
  Stream<BatteryStatus?> watch() => Stream.multi((listener) {
    listeners++;
    listener.add(status);
    final sub = _changes.stream.listen(listener.add);
    listener.onCancel = () {
      listeners--;
      return sub.cancel();
    };
  });

  @override
  Future<void> dispose() async {}
}

BatteryStatus _draining(double? watts) =>
    BatteryStatus(percent: 70, powerWatts: watts);

class _Quick extends UnsupportedQuickSettings {
  int? tdp = 15;
  Completer<void>? gate;
  bool fails = false;

  @override
  Future<TdpRange?> readTdp() async {
    await gate?.future;
    if (fails) throw StateError('bus gone');
    final watts = tdp;
    return watts == null ? null : TdpRange(min: 4, max: 30, current: watts);
  }
}

class _Monitor extends UnsupportedSystemMonitor {
  @override
  Future<SystemTelemetry?> read() async => SystemTelemetry(gpuPercent: 90);
}

class _Store extends MemoryEnergyLogStore {
  _Store([super.games]);

  int writes = 0;
  bool fails = false;

  @override
  Future<void> write(Map<String, GameEnergy> games) async {
    writes++;
    if (fails) throw const StoreException('disk full');
    await super.write(games);
  }
}

class _Session {
  _Session(this.async, [Map<String, GameEnergy> saved = const {}])
    : store = _Store(saved) {
    container = ProviderContainer(
      overrides: [
        batteryPortProvider.overrideWithValue(battery),
        quickSettingsPortProvider.overrideWithValue(quick),
        systemMonitorPortProvider.overrideWithValue(_Monitor()),
        energyLogStoreProvider.overrideWithValue(store),
      ],
    );
    log = container.read(energyLogProvider.notifier);
    async.flushMicrotasks();
  }

  final FakeAsync async;
  final battery = _Battery();
  final quick = _Quick();
  final _Store store;
  late final ProviderContainer container;
  late final EnergyLogNotifier log;

  void to(LifecycleState state, {String id = 'a'}) {
    log.observe(FollowedSession(state: state, applicationId: id, title: id));
    async.flushMicrotasks();
  }

  void pass(int minutes) => async.elapse(Duration(minutes: minutes));

  Map<int, PowerAverage> averages([String id = 'a']) =>
      container.read(energyLogProvider).value?[id]?.byTdp ?? const {};
}

void main() {
  void session(
    String name,
    void Function(_Session s) body, {
    Map<String, GameEnergy> saved = const {},
  }) => test(name, () {
    fakeAsync((async) {
      final s = _Session(async, saved);
      body(s);
      s.container.dispose();
      async.flushMicrotasks();
      expect(async.periodicTimerCount, 0);
      expect(s.battery.listeners, 0);
    });
  });

  group('sampling', () {
    session('one sample a minute, filed under the power limit', (s) {
      s.to(LifecycleState.running);
      s.pass(2);
      s.quick.tdp = 10;
      s.battery.become(_draining(14));
      s.pass(3);
      s.quick.tdp = null;
      s.pass(1);
      expect(s.averages(), {
        15: const PowerAverage(minutes: 2, watts: 20, gpuPercent: 90),
        10: const PowerAverage(minutes: 3, watts: 14, gpuPercent: 90),
        GameEnergy.noTdp: const PowerAverage(
          minutes: 1,
          watts: 14,
          gpuPercent: 90,
        ),
      });
    });

    session('nothing while plugged in, unreported or absurd', (s) {
      s.battery.status = const BatteryStatus(
        percent: 70,
        charge: BatteryCharge.charging,
        powerWatts: 40,
      );
      s.to(LifecycleState.running);
      s.pass(3);
      for (final status in [null, _draining(null), _draining(900)]) {
        s.battery.become(status);
        s.pass(2);
      }
      expect(s.averages(), isEmpty);
    });

    session('a paused game is not measured, nor the battery followed', (s) {
      s.to(LifecycleState.running);
      s.pass(1);
      s.to(LifecycleState.paused);
      expect(s.battery.listeners, 0);
      s.pass(30);
      expect(s.averages()[15]!.minutes, 1);
      s.to(LifecycleState.running);
      s.pass(1);
      expect(s.averages()[15]!.minutes, 2);
    });

    session('a reading that outlives the game is dropped', (s) {
      final gate = s.quick.gate = Completer<void>();
      s.to(LifecycleState.running);
      s.pass(1);
      s.to(LifecycleState.stopped);
      s.to(LifecycleState.running, id: 'b');
      gate.complete();
      s.async.flushMicrotasks();
      expect(s.averages(), isEmpty);
      expect(s.averages('b'), isEmpty);
    });

    session('a failed reading skips the minute, not the next ones', (s) {
      s.quick.fails = true;
      s.to(LifecycleState.running);
      s.pass(1);
      s.quick.fails = false;
      s.pass(1);
      expect(s.averages()[15]!.minutes, 1);
    });
  });

  group('saving', () {
    session('every five samples, then at the end', (s) {
      s.to(LifecycleState.running);
      s.pass(4);
      expect(s.store.writes, 0);
      s.pass(1);
      expect(s.store.writes, 1);
      s.pass(2);
      s.to(LifecycleState.stopped);
      expect(s.store.writes, 2);
      expect(s.store.games['a']!.byTdp[15]!.minutes, 7);
      s.pass(60);
      expect(s.store.writes, 2);
    });

    session('a failed write is caught up by the next one', (s) {
      s.store.fails = true;
      s.to(LifecycleState.running);
      s.pass(5);
      s.store.fails = false;
      s.pass(5);
      expect(s.store.games['a']!.byTdp[15]!.minutes, 10);
    });

    session(
      'adds to what was saved, other games untouched',
      (s) {
        s.to(LifecycleState.running);
        s.pass(1);
        s.to(LifecycleState.stopped);
        expect(
          s.store.games['a']!.byTdp[15],
          const PowerAverage(minutes: 4, watts: 11, gpuPercent: 90),
        );
        expect(s.store.games['b'], isNotNull);
      },
      saved: {
        'a': GameEnergy(const {15: PowerAverage(minutes: 3, watts: 8)}),
        'b': GameEnergy(const {8: PowerAverage(minutes: 9, watts: 9)}),
      },
    );
  });

  group('GameEnergy', () {
    test('no average before five minutes', () {
      expect(
        GameEnergy(const {15: PowerAverage(minutes: 4, watts: 19)}).watts,
        isNull,
      );
      final energy = GameEnergy(const {
        15: PowerAverage(minutes: 30, watts: 20),
        10: PowerAverage(minutes: 10, watts: 12),
        8: PowerAverage(minutes: 2, watts: 9),
        GameEnergy.noTdp: PowerAverage(minutes: 60, watts: 20),
      });
      expect(energy.watts, closeTo(19, .01));
      expect(energy.mostPlayed(3).map((e) => e.$1), [10, 15]);
      expect(energy.mostPlayed(1).map((e) => e.$1), [15]);
    });

    test('old minutes fade past the window', () {
      var average = const PowerAverage(minutes: PowerAverage.window, watts: 20);
      for (var i = 0; i < PowerAverage.window * 3; i++) {
        average = average.plus(10, null);
      }
      expect(average.minutes, PowerAverage.window);
      expect(average.watts, closeTo(10, .6));
    });

    test('a full battery at that rate', () {
      expect(fullChargeAt(19, 49.2), const Duration(minutes: 155));
      expect(fullChargeAt(19, null), isNull);
      expect(
        const AppStrings('fr').powerDraw(
          19.2,
          fullCharge: const Duration(minutes: 155),
          gpuPercent: 97,
        ),
        '19 W · environ 2 h 35 · GPU 97 %',
      );
    });
  });

  group('FileEnergyLogStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('energy_log'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('round trip', () async {
      final store = FileEnergyLogStore(path: '${dir.path}/energy_log.json');
      expect(await store.read(), isEmpty);
      final games = {
        'steam:1': GameEnergy(const {
          15: PowerAverage(minutes: 12, watts: 19.25, gpuPercent: 97.5),
          GameEnergy.noTdp: PowerAverage(minutes: 3, watts: 22),
        }),
      };
      await store.write(games);
      expect(await store.read(), games);
    });

    test('damaged entries are left out', () async {
      final file = File('${dir.path}/energy_log.json')
        ..writeAsStringSync(
          '{"games":{"a":{"15":{"minutes":9999,"watts":19},'
          '"x":{"minutes":1,"watts":19},"10":{"minutes":0,"watts":5},'
          '"8":{"minutes":4,"watts":-3},"9":7},"b":[]}}',
        );
      expect(await FileEnergyLogStore(path: file.path).read(), {
        'a': GameEnergy(const {
          15: PowerAverage(minutes: PowerAverage.window, watts: 19),
        }),
      });
      file.writeAsStringSync('nope');
      expect(await FileEnergyLogStore(path: file.path).read(), isEmpty);
    });
  });

  test('UPower gives the capacity of the battery', () {
    BatteryStatus? read(Object? full) => translateUPower({
      'IsPresent': true,
      'Type': 2,
      'Percentage': 50.0,
      'State': 2,
      'EnergyFull': full,
    });
    expect(read(47.5)!.fullWattHours, 47.5);
    expect(read(0.0)!.fullWattHours, isNull);
    expect(read(null)!.fullWattHours, isNull);
  });
}
