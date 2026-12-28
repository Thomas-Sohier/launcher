import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/energy/models/energy_advice.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_settings.dart';

PowerAverage _gpu(double percent, {int minutes = 10}) =>
    PowerAverage(minutes: minutes, watts: 14, gpuPercent: percent);

List<EnergyAdvice> _advice({
  bool onBattery = true,
  int tdp = 12,
  int fps = 40,
  int hz = 60,
  int brightness = 40,
  PowerAverage? measured,
}) => energyAdvice(
  onBattery: onBattery,
  tdpWatts: tdp,
  minTdpWatts: 5,
  fpsLimit: fps,
  refreshRate: hz,
  screenRates: const [60, 144],
  brightnessPercent: brightness,
  measured: measured,
);

void main() {
  test('nothing to say when all is well, or plugged in', () {
    expect(_advice(measured: _gpu(90)), isEmpty);
    expect(
      _advice(onBattery: false, fps: 0, brightness: 100, measured: _gpu(20)),
      isEmpty,
    );
  });

  test('a quiet GPU under a held limit: two watts less', () {
    expect(_advice(measured: _gpu(52)), [
      const LowerTdp(gpuPercent: 52, watts: 10),
    ]);
    expect(_advice(measured: _gpu(52, minutes: 1)), isEmpty);
    expect(_advice(tdp: 6, measured: _gpu(52)), isEmpty);
  });

  test('no frame limit, then a fast screen, never both', () {
    expect(_advice(fps: 0, hz: 144, measured: _gpu(20)), [const LimitFrames()]);
    expect(_advice(fps: 48, hz: 144), [
      const SlowerScreen(hz: 144, lowest: 60),
    ]);
  });

  test('two lines at most, the screen last', () {
    expect(_advice(brightness: 85), [const DimScreen(85)]);
    expect(_advice(fps: 48, hz: 144, brightness: 85, measured: _gpu(50)), [
      const SlowerScreen(hz: 144, lowest: 60),
      const LowerTdp(gpuPercent: 50, watts: 10),
    ]);
  });

  test('the rate worth showing next to a limit', () {
    expect(costlyRefreshRate(144, const [60, 144]), 144);
    expect(costlyRefreshRate(60, const [60, 144]), isNull);
    expect(costlyRefreshRate(0, const [60, 144]), isNull);
    expect(costlyRefreshRate(144, const []), isNull);
    expect(costlyRefreshRate(null, const [60]), isNull);
  });
}
