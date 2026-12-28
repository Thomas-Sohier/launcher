import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_layers.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';

const _eco = EcoCap(tdpWatts: 10, fpsLimit: 30, refreshRate: 60);
const _home = HomeCap(tdpWatts: 8, fpsLimit: 60, refreshRate: 60);

void main() {
  const under = LayerInput(
    fpsLimit: 0,
    refreshRate: 144,
    screenRates: [60, 144],
    performanceProfile: customProfile,
    tdpWatts: 25,
    epp: 'performance',
    eppOptions: ['power', 'performance'],
  );

  test('no layer says nothing', () {
    final plan = planLayers(under);
    expect(plan, (
      refreshRate: null,
      fpsLimit: null,
      epp: null,
      cpuBoost: null,
      tdp: null,
    ));
  });

  test('mains power sets rate and TDP, up or down', () {
    final plan = planLayers(
      under,
      powerSource: (pluggedIn: true, tdpWatts: 28, refreshRate: 60),
    );
    expect(plan.refreshRate, 60);
    expect(plan.tdp, (watts: 28, onlyLower: false));
    expect(plan.fpsLimit, isNull);
  });

  test('battery power only lowers', () {
    LayerPlan plan(int tdp, int rate, {PerfCap? cap}) => planLayers(
      LayerInput(
        refreshRate: rate,
        screenRates: const [48, 60, 144],
        performanceProfile: customProfile,
        tdpWatts: tdp,
      ),
      powerSource: (pluggedIn: false, tdpWatts: 15, refreshRate: 60),
      cap: cap,
    );
    expect(plan(25, 144).tdp, (watts: 15, onlyLower: false));
    expect(plan(25, 144).refreshRate, 60);
    expect(plan(8, 48).tdp, (watts: 8, onlyLower: false));
    expect(plan(8, 48).refreshRate, isNull);
    expect(plan(12, 0).refreshRate, 60);
    expect(plan(8, 60, cap: _eco).tdp, (watts: 8, onlyLower: false));
    expect(plan(12, 60, cap: _eco).tdp, (watts: 10, onlyLower: false));
  });

  test('battery power sets a TDP in an unknown mode, not in low-power', () {
    LayerPlan plan(String mode) => planLayers(
      LayerInput(performanceProfile: mode),
      powerSource: (pluggedIn: false, tdpWatts: 15, refreshRate: 60),
    );
    expect(plan('performance').tdp, (watts: 15, onlyLower: false));
    expect(plan('low-power').tdp, isNull);
  });

  test('an unsupported source rate is ignored', () {
    final plan = planLayers(
      under,
      powerSource: (pluggedIn: true, tdpWatts: 15, refreshRate: 90),
    );
    expect(plan.refreshRate, isNull);
  });

  test('Eco caps what the power source wants', () {
    final plan = planLayers(
      under,
      powerSource: (pluggedIn: true, tdpWatts: 28, refreshRate: 144),
      cap: _eco,
    );
    expect(plan.refreshRate, 60);
    expect(plan.tdp, (watts: 10, onlyLower: false));
    expect(plan.fpsLimit, 30);
    expect(plan.epp, 'power');

    final lower = planLayers(
      under,
      powerSource: (pluggedIn: true, tdpWatts: 8, refreshRate: 60),
      cap: _eco,
    );
    expect(lower.tdp, (watts: 8, onlyLower: false));
  });

  test('a cap never raises', () {
    final plan = planLayers(
      const LayerInput(
        fpsLimit: 25,
        refreshRate: 40,
        screenRates: [40, 60],
        performanceProfile: customProfile,
        tdpWatts: 7,
        epp: 'power',
        eppOptions: ['power'],
      ),
      cap: _eco,
    );
    expect(plan.refreshRate, isNull);
    expect(plan.fpsLimit, isNull);
    expect(plan.epp, isNull);
    expect(plan.tdp, (watts: 7, onlyLower: false));
  });

  test('outside custom the TDP underneath is unknown', () {
    final plan = planLayers(
      const LayerInput(performanceProfile: 'balanced'),
      cap: _eco,
    );
    expect(plan.tdp, (watts: 10, onlyLower: true));
  });

  test('Home limits frames only along with the refresh rate', () {
    final plan = planLayers(under, cap: _home);
    expect(plan.refreshRate, 60);
    expect(plan.fpsLimit, 60);
    expect(plan.epp, isNull);

    final low = planLayers(
      const LayerInput(fpsLimit: 0, refreshRate: 60, screenRates: [60, 144]),
      cap: _home,
    );
    expect(low.fpsLimit, isNull);
  });

  test('a dynamic rate is capped from the active one', () {
    LayerPlan plan(int? active) => planLayers(
      LayerInput(
        refreshRate: 0,
        activeRate: active,
        screenRates: const [60, 144],
      ),
      cap: _eco,
    );
    expect(plan(144).refreshRate, 60);
    expect(plan(null).refreshRate, 60);
    expect(plan(60).refreshRate, isNull);
  });

  test('eco turns the boost off, unless it is off, unknown or by hand', () {
    LayerPlan plan({required bool? boost, Set<PerfField> byHand = const {}}) =>
        planLayers(
          LayerInput(cpuBoost: boost),
          cap: _eco,
          capOverrides: byHand,
        );
    expect(plan(boost: true).cpuBoost, isFalse);
    expect(plan(boost: false).cpuBoost, isNull);
    expect(plan(boost: null).cpuBoost, isNull);
    expect(plan(boost: true, byHand: {PerfField.cpuBoost}).cpuBoost, isNull);
    expect(
      planLayers(const LayerInput(cpuBoost: true), cap: _home).cpuBoost,
      isNull,
    );
  });

  test('caps compare by kind and values', () {
    expect(_eco, const EcoCap(tdpWatts: 10, fpsLimit: 30, refreshRate: 60));
    expect(
      _eco,
      isNot(const HomeCap(tdpWatts: 10, fpsLimit: 30, refreshRate: 60)),
    );
  });
}
