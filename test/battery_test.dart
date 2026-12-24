import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/application/linux_battery.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';

class _Source implements UPowerSource {
  _Source(this.props);
  Map<String, Object?>? props;
  bool fails = false;
  final _c = StreamController<void>.broadcast();
  int reads = 0;
  bool get watched => _c.hasListener;
  @override
  Future<Map<String, Object?>?> read() async {
    reads++;
    if (fails) throw StateError('no bus');
    return props;
  }

  @override
  Stream<void> get changes => _c.stream;
  void poke() => _c.add(null);
  bool closed = false;
  @override
  Future<void> close() async {
    closed = true;
    unawaited(_c.close());
  }
}

Map<String, Object?> _p(int state, double pct, {int tte = 0, int ttf = 0}) => {
  'IsPresent': true,
  'Type': 2,
  'State': state,
  'Percentage': pct,
  'TimeToEmpty': tte,
  'TimeToFull': ttf,
};

void main() {
  group('translateUPower', () {
    test('discharging with autonomy', () {
      final s = translateUPower(_p(2, 63.4, tte: 3600))!;
      expect(s.percent, 63);
      expect(s.charge, BatteryCharge.discharging);
      expect(s.remaining, const Duration(hours: 1));
      expect(s.low, isFalse);
    });
    test('charging and pending charge', () {
      expect(translateUPower(_p(1, 50, ttf: 60))!.charging, isTrue);
      expect(translateUPower(_p(5, 50))!.charging, isTrue);
      expect(translateUPower(_p(1, 50))!.remaining, isNull);
    });
    test('full and low', () {
      expect(translateUPower(_p(4, 100))!.charge, BatteryCharge.full);
      expect(translateUPower(_p(2, 10))!.low, isTrue);
      expect(translateUPower(_p(1, 10))!.low, isFalse);
    });
    test('absent', () {
      expect(translateUPower(null), isNull);
      expect(translateUPower({..._p(2, 50), 'IsPresent': false}), isNull);
      expect(translateUPower({..._p(2, 50), 'Type': 1}), isNull);
    });
  });

  group('LinuxBattery', () {
    test('follows live changes', () async {
      final src = _Source(_p(2, 80));
      final got = <BatteryStatus?>[];
      final done = Completer<void>();
      LinuxBattery(source: src).watch().listen(got.add, onDone: done.complete);
      await pumpEventQueue();
      src.props = _p(1, 80);
      src.poke();
      await pumpEventQueue();
      src.poke(); // unchanged: no duplicate
      await pumpEventQueue();
      await src.close();
      await done.future;
      expect(got.map((e) => e?.charge), [
        BatteryCharge.discharging,
        BatteryCharge.charging,
      ]);
    });
    test('falls back to no battery when UPower fails', () async {
      final src = _Source(null)..fails = true;
      expect(await LinuxBattery(source: src).watch().first, isNull);
    });
    test('dispose closes the source', () async {
      final src = _Source(null);
      await LinuxBattery(source: src).dispose();
      expect(src.closed, isTrue);
    });
    test('listeners share one upstream and one read per change', () async {
      final src = _Source(_p(2, 80));
      final battery = LinuxBattery(source: src);
      final first = <int?>[];
      final second = <int?>[];
      final a = battery.watch().listen((s) => first.add(s?.percent));
      final b = battery.watch().listen((s) => second.add(s?.percent));
      await pumpEventQueue();
      expect(src.reads, 1);

      src.props = _p(2, 79);
      src.poke();
      await pumpEventQueue();
      expect(src.reads, 2);
      expect(first, [80, 79]);
      expect(second, [80, 79]);

      // A late listener gets the last value without a read.
      expect((await battery.watch().first)?.percent, 79);
      expect(src.reads, 2);

      await a.cancel();
      expect(src.watched, isTrue);
      await b.cancel();
      expect(src.watched, isFalse);

      // Listening again reads again: nothing stale is replayed.
      src.props = _p(2, 50);
      expect((await battery.watch().first)?.percent, 50);
      expect(src.reads, 3);
    });
    test('dispose ends the listeners and the upstream', () async {
      final src = _Source(_p(2, 80));
      final battery = LinuxBattery(source: src);
      var done = false;
      battery.watch().listen((_) {}, onDone: () => done = true);
      await pumpEventQueue();
      await battery.dispose();
      await pumpEventQueue();
      expect(done, isTrue);
      expect(src.watched, isFalse);
      expect(src.closed, isTrue);
    });
    test('UnsupportedBattery hides the indicator', () async {
      expect(await const UnsupportedBattery().watch().first, isNull);
    });
  });

  test('show_battery round-trips, default true', () {
    expect(const Settings().statusBar.showBattery, isTrue);
    const off = Settings(statusBar: StatusBarSettings(showBattery: false));
    expect(off.statusBar.showBattery, isFalse);
    expect(off == const Settings(), isFalse);
  });
}
