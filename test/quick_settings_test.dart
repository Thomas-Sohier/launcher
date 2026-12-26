import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/quick_menu/application/backlight.dart';
import 'package:switch_launcher/src/features/quick_menu/application/cpu_control_source.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_quick_settings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/steamos_manager_source.dart';

class _Steamos implements SteamOsManagerSource {
  String current = 'balanced';
  int? watts;
  bool tdpExposed = true;
  bool? boost;

  @override
  Future<List<String>> availableProfiles() async => [
    'low-power',
    'balanced',
    'performance',
    'custom',
  ];
  @override
  Future<String?> profile() async => current;
  @override
  Future<void> setProfile(String id) async => current = id;
  @override
  Future<({int min, int max, int current})?> tdp() async =>
      tdpExposed ? (min: 4, max: 30, current: watts ?? 15) : null;
  @override
  Future<void> setTdp(int w) async => watts = w;
  @override
  Future<GpuClockInfo?> gpuClock() async => null;
  @override
  Future<void> setGpuClock(int mhz) async {}
  @override
  Future<void> resetGpuClock() async {}
  @override
  Future<bool?> cpuBoost() async => boost;
  @override
  Future<void> setCpuBoost({required bool enabled}) async => boost = enabled;

  bool closed = false;
  bool failClose = false;

  @override
  Future<void> close() async {
    if (failClose) throw StateError('close');
    closed = true;
  }
}

class _Cpu implements CpuControlSource {
  bool? boost = true;
  bool? smt = true;
  int totalCores = 16;
  int enabledCores = 16;
  bool closed = false;

  @override
  Future<bool?> boostEnabled() async => boost;
  @override
  Future<void> setBoostEnabled({required bool enabled}) async =>
      boost = enabled;
  @override
  Future<bool?> smtEnabled() async => smt;
  @override
  Future<void> setSmtEnabled({required bool enabled}) async => smt = enabled;
  @override
  Future<({int count, int enabled})?> cores() async =>
      (count: totalCores, enabled: enabledCores);
  @override
  Future<void> setCoresEnabled(int count) async => enabledCores = count;
  @override
  Future<void> close() async => closed = true;
}

class _Logind implements LogindBrightnessSink {
  final calls = <(String, String, int)>[];
  @override
  Future<void> set(String subsystem, String device, int value) async =>
      calls.add((subsystem, device, value));

  bool closed = false;
  bool failClose = false;

  @override
  Future<void> close() async {
    if (failClose) throw StateError('close');
    closed = true;
  }
}

class _Backlight implements BacklightReader {
  @override
  Future<Backlight?> read() async => const Backlight('amdgpu_bl1', 50, 100);
}

void main() {
  test('wpctl argv are fixed literals', () {
    expect(LinuxQuickSettings.volumeGetArgv(), [
      'wpctl',
      'get-volume',
      '@DEFAULT_AUDIO_SINK@',
    ]);
    expect(LinuxQuickSettings.volumeSetArgv(0.456), [
      'wpctl',
      'set-volume',
      '@DEFAULT_AUDIO_SINK@',
      '0.46',
    ]);
    expect(LinuxQuickSettings.volumeSetArgv(7).last, '1.00');
    expect(LinuxQuickSettings.volumeMuteArgv(muted: true), [
      'wpctl',
      'set-mute',
      '@DEFAULT_AUDIO_SINK@',
      '1',
    ]);
    expect(LinuxQuickSettings.volumeMuteArgv(muted: false), [
      'wpctl',
      'set-mute',
      '@DEFAULT_AUDIO_SINK@',
      '0',
    ]);
    expect(parseWpctlVolume('Volume: 0.45'), 0.45);
    expect(parseWpctlVolume('Volume: 0.30 [MUTED]'), 0.30);
    expect(parseWpctlVolumeState('Volume: 0.45'), (volume: 0.45, muted: false));
    expect(parseWpctlVolumeState('Volume: 0.30 [MUTED]'), (
      volume: 0.30,
      muted: true,
    ));
    expect(parseWpctlVolume('garbage'), isNull);
    expect(parseWpctlVolumeState('garbage'), isNull);
  });

  test(
    'read gathers every source; the setters hit the right backend',
    () async {
      final calls = <List<String>>[];
      final steamos = _Steamos();
      final logind = _Logind();
      final settings = LinuxQuickSettings(
        steamos: steamos,
        logind: logind,
        backlight: _Backlight(),
        runner: (exe, args) async {
          calls.add([exe, ...args]);
          return ProcessResult(1, 0, 'Volume: 0.40\n', '');
        },
      );

      final read = await settings.read();
      expect(read.volume, 0.40);
      expect(read.brightness, 0.5);
      expect(read.profile, 'balanced');
      expect(read.tdp, const TdpRange(min: 4, max: 30, current: 15));

      await settings.setVolume(0.6);
      expect(calls.last, [
        'wpctl',
        'set-volume',
        '@DEFAULT_AUDIO_SINK@',
        '0.60',
      ]);
      await settings.setBrightness(0.8);
      expect(logind.calls.single, ('backlight', 'amdgpu_bl1', 80));
      await settings.setBrightness(0);
      expect(logind.calls.last.$3, 1, reason: 'never fully off');
      await settings.setPerformanceProfile('performance');
      expect(steamos.current, 'performance');
      await settings.setTdp(20);
      expect(steamos.watts, 20);
    },
  );

  test('TDP is optional: absent interface leaves it null', () async {
    final steamos = _Steamos()..tdpExposed = false;
    final settings = LinuxQuickSettings(
      steamos: steamos,
      backlight: _Backlight(),
      runner: (_, __) async => ProcessResult(1, 1, '', ''),
    );
    final read = await settings.read();
    expect(read.tdp, isNull);
    expect(read.volume, isNull);
  });

  test('dispose closes both sources even when one fails', () async {
    for (final failing in ['steamos', 'logind']) {
      final steamos = _Steamos()..failClose = failing == 'steamos';
      final logind = _Logind()..failClose = failing == 'logind';
      await LinuxQuickSettings(steamos: steamos, logind: logind).dispose();
      expect(steamos.closed, failing != 'steamos');
      expect(logind.closed, failing != 'logind');
    }
  });

  test('failures become typed exceptions', () async {
    final settings = LinuxQuickSettings(
      backlight: _Backlight(),
      runner: (_, __) async => ProcessResult(1, 1, '', 'no sink'),
    );
    await expectLater(
      settings.setVolume(0.5),
      throwsA(
        isA<QuickSettingsException>()
            .having((e) => e.setting, 'setting', QuickSetting.volume)
            .having((e) => e.message, 'message', 'no sink'),
      ),
    );
    await expectLater(
      settings.setTdp(10),
      throwsA(isA<QuickSettingsException>()),
    );
    await expectLater(
      settings.setBrightness(0.5),
      throwsA(isA<QuickSettingsException>()),
    );
  });

  test('rapid volume writes: one in flight, last value wins', () async {
    final gate = Completer<void>();
    final argvs = <List<String>>[];
    final settings = LinuxQuickSettings(
      backlight: _Backlight(),
      runner: (exe, args) async {
        argvs.add(args);
        if (argvs.length == 1) await gate.future;
        return ProcessResult(0, 0, '', '');
      },
    );
    final all = Future.wait([
      settings.setVolume(0.1),
      settings.setVolume(0.2),
      settings.setVolume(0.3),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(argvs, hasLength(1));
    gate.complete();
    await all;
    expect(argvs.map((a) => a.last), ['0.10', '0.30']);
  });

  test('the fallback reads nothing and refuses writes', () async {
    const port = UnsupportedQuickSettings();
    final read = await port.read();
    expect(read.brightness, isNull);
    expect(read.hasProfiles, isFalse);
    await expectLater(
      port.setVolume(0.5),
      throwsA(isA<QuickSettingsException>()),
    );
  });

  test('GPU clock steps: auto, min..max by 100, back to auto under min', () {
    const auto = GpuClockRange(min: 800, max: 900, current: 800, manual: false);
    expect(auto.stepped(-1), auto);
    final first = auto.stepped(1);
    expect((first.manual, first.current), (true, 800));
    expect(first.target, 800);
    final top = first.stepped(1).stepped(1);
    expect(top.current, 900);
    expect(top.stepped(-1).stepped(-1).manual, isFalse);
    expect(top.stepped(-1).stepped(-1).target, isNull);
  });

  test(
    'LinuxQuickSettings reads and writes CPU boost, SMT and cores',
    () async {
      final steamos = _Steamos()..boost = false;
      final cpu = _Cpu();
      final settings = LinuxQuickSettings(steamos: steamos, cpu: cpu);

      final read = await settings.read();
      expect(read.cpuBoost, isFalse);
      expect(read.smtEnabled, isTrue);
      expect(read.cpuCores, const CpuCoresRange(min: 2, max: 16, current: 16));

      await settings.setCpuBoost(enabled: true);
      expect(steamos.boost, isTrue);

      await settings.setSmt(enabled: false);
      expect(cpu.smt, isFalse);

      await settings.setCpuCores(8);
      expect(cpu.enabledCores, 8);

      await settings.dispose();
      expect(cpu.closed, isTrue);
    },
  );

  test(
    'GPU clock shrinks neither max nor throws when manual mode raises floor',
    () async {
      final steamos = _LegionGpuSteamos();
      final settings = LinuxQuickSettings(steamos: steamos);

      // Auto mode advertises 800..2700.
      final initial = await settings.read();
      expect(
        initial.gpuClock,
        const GpuClockRange(min: 800, max: 2700, current: 800, manual: false),
      );

      // Stepping up requests 800 MHz, which fails once and raises floor to 1100
      // while reporting max=1100 in manual mode.
      final requested = initial.gpuClock!.stepped(1);
      expect(requested.target, 800);
      await settings.setGpuClock(requested.target);

      expect(steamos.calls, [800, 1100]);
      final after = await settings.read();
      expect(
        after.gpuClock,
        const GpuClockRange(min: 1100, max: 2700, current: 1100, manual: true),
      );

      // Stepping up now climbs cleanly from 1100 -> 1200 .. 2700.
      final next = after.gpuClock!.stepped(1);
      expect((next.manual, next.current), (true, 1200));
      var top = after.gpuClock!;
      for (var i = 0; i < 30; i++) {
        top = top.stepped(1);
      }
      expect(top.current, 2700);
    },
  );
}

class _LegionGpuSteamos extends _Steamos {
  bool manual = false;
  int currentClock = 800;
  final calls = <int>[];

  @override
  Future<GpuClockInfo?> gpuClock() async => manual
      ? GpuClockInfo(min: 1100, max: 1100, current: currentClock, manual: true)
      : GpuClockInfo(min: 800, max: 2700, current: currentClock, manual: false);

  @override
  Future<void> setGpuClock(int mhz) async {
    calls.add(mhz);
    if (mhz < 1100) {
      manual = true;
      currentClock = 1100;
      throw StateError('rejected clock $mhz < 1100');
    }
    manual = true;
    currentClock = mhz;
  }
}
