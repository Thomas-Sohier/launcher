import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_writer.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

CatalogApplication _game(String id, ApplicationLaunchSpec spec) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: id,
      source: const CatalogSource(kind: CatalogSourceKind.manual),
      title: id,
      launchSpec: spec,
    );

class _FakeCpuFreq implements CpuFreqPort {
  _FakeCpuFreq(this.log, {this.range});

  final List<String> log;
  CpuFreqRange? range;
  bool available = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<CpuFreqRange?> read() async => range;

  @override
  Future<void> setMaxFreqMhz(int? mhz) async {
    log.add('cpufreq:${mhz ?? 'auto'}');
  }

  @override
  Future<void> dispose() async {}
}

class _FakeApuPower implements ApuPowerPort {
  _FakeApuPower(this.log, {this.limits});

  final List<String> log;
  ApuPowerLimits? limits;

  @override
  Future<ApuPowerCapabilities> capabilities() async =>
      const ApuPowerCapabilities(
        supportsSppt: true,
        supportsFppt: true,
        supportsThermalLimit: true,
      );

  @override
  Future<ApuPowerLimits?> read() async => limits;

  @override
  Future<void> apply({
    int? splWatts,
    int? spptWatts,
    int? fpptWatts,
    int? thermalLimitC,
  }) async {
    log.add(
      'apu:spl=$splWatts,sppt=$spptWatts,fppt=$fpptWatts,temp=$thermalLimitC',
    );
  }

  @override
  Future<void> dispose() async {}
}

class _FakeGpuClockRange implements GpuClockRangePort {
  _FakeGpuClockRange(this.log, {this.bounds});

  final List<String> log;
  GpuClockBounds? bounds;
  bool available = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<GpuClockBounds?> read() async => bounds;

  @override
  Future<void> setRange({int? minMhz, int? maxMhz}) async {
    log.add('gpurange:min=${minMhz ?? 'auto'},max=${maxMhz ?? 'auto'}');
  }

  @override
  Future<void> dispose() async {}
}

class _FakeQuick implements QuickSettingsPort {
  _FakeQuick(this.log);

  final List<String> log;
  String profile = 'custom';
  TdpRange tdp = const TdpRange(min: 5, max: 30, current: 15);
  GpuClockRange gpuClock = const GpuClockRange(
    min: 800,
    max: 2700,
    current: 800,
    manual: false,
  );

  @override
  Future<double?> readBrightness() async => null;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    profiles: const ['balanced', 'custom'],
    profile: profile,
    tdp: tdp,
    gpuClock: gpuClock,
  );

  @override
  Future<TdpRange?> readTdp() async => tdp;

  @override
  Future<void> setBrightness(double v) async {}

  @override
  Future<void> setVolume(double v) async {}

  @override
  Future<void> setVolumeMuted({required bool muted}) async {}

  @override
  Future<void> setPerformanceProfile(String id) async {
    profile = id;
    log.add('prof:$id');
  }

  @override
  Future<void> setTdp(int watts) async => log.add('tdp:$watts');

  @override
  Future<void> setGpuClock(int? mhz) async => log.add('gpu:$mhz');

  @override
  Future<void> setCpuBoost({required bool enabled}) async {}

  @override
  Future<void> setSmt({required bool enabled}) async {}

  @override
  Future<void> setCpuCores(int count) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('buildVramLimitEnv', () {
    test('returns empty map when limitMb <= 0', () {
      expect(buildVramLimitEnv(0), isEmpty);
      expect(buildVramLimitEnv(-1024), isEmpty);
    });

    test('builds DXVK_CONFIG and override_vram_size with clamped sharedMb', () {
      expect(buildVramLimitEnv(6144), {
        'DXVK_CONFIG': 'dxgi.maxDeviceMemory=6144;dxgi.maxSharedMemory=2048',
        'override_vram_size': '6144',
      });
      expect(buildVramLimitEnv(2048), {
        'DXVK_CONFIG': 'dxgi.maxDeviceMemory=2048;dxgi.maxSharedMemory=1024',
        'override_vram_size': '2048',
      });
      expect(buildVramLimitEnv(512), {
        'DXVK_CONFIG': 'dxgi.maxDeviceMemory=512;dxgi.maxSharedMemory=512',
        'override_vram_size': '512',
      });
    });

    test('merges cleanly with existing DXVK_CONFIG without clobbering', () {
      final env = buildVramLimitEnv(
        8192,
        existingDxvkConfig:
            'dxgi.syncInterval = 1; dxgi.maxDeviceMemory = 4096 ; '
            'd3d9.maxFrameLatency=1; dxgi.maxSharedMemory=1024;',
      );
      expect(env, {
        'DXVK_CONFIG':
            'dxgi.syncInterval = 1;d3d9.maxFrameLatency=1;'
            'dxgi.maxDeviceMemory=8192;dxgi.maxSharedMemory=2048',
        'override_vram_size': '8192',
      });
    });

    test('normalizes newline-delimited DXVK_CONFIG entries to semicolons', () {
      final env = buildVramLimitEnv(
        6144,
        existingDxvkConfig:
            'dxgi.syncInterval = 1\ndxgi.maxDeviceMemory = 4096\n'
            'd3d9.maxFrameLatency = 2\n',
      );
      expect(env, {
        'DXVK_CONFIG':
            'dxgi.syncInterval = 1;d3d9.maxFrameLatency = 2;'
            'dxgi.maxDeviceMemory=6144;dxgi.maxSharedMemory=2048',
        'override_vram_size': '6144',
      });
    });
  });

  group('applyLaunchConfig VRAM limit', () {
    final topology = buildTopologyFromSiblings(['0,1']);

    test('injects VRAM env when vramLimitMb > 0', () async {
      final game = _game(
        'test:vram',
        const ApplicationLaunchSpec(
          executable: '/games/App',
          environment: {'DXVK_CONFIG': 'dxgi.syncInterval=1'},
        ),
      );
      final prepared = await applyLaunchConfig(
        game,
        prepareEnhancements: (app) async => app,
        config: const GamePerfProfile(vramLimitMb: 6144),
        readCpuTopology: () async => topology,
        exeRunner: '',
      );
      expect(
        prepared.launchSpec.environment['DXVK_CONFIG'],
        'dxgi.syncInterval=1;dxgi.maxDeviceMemory=6144;dxgi.maxSharedMemory=2048',
      );
      expect(prepared.launchSpec.environment['override_vram_size'], '6144');
    });

    test('skips VRAM env when vramLimitMb is null or 0', () async {
      final game = _game(
        'test:auto',
        const ApplicationLaunchSpec(executable: '/games/App'),
      );
      for (final limit in const [null, 0]) {
        final prepared = await applyLaunchConfig(
          game,
          prepareEnhancements: (app) async => app,
          config: GamePerfProfile(vramLimitMb: limit),
          readCpuTopology: () async => topology,
          exeRunner: '',
        );
        expect(prepared.launchSpec.environment, isEmpty);
      }
    });

    test('explicit customEnv overrides injected VRAM env', () async {
      final game = _game(
        'test:override',
        const ApplicationLaunchSpec(executable: '/games/App'),
      );
      final prepared = await applyLaunchConfig(
        game,
        prepareEnhancements: (app) async => app,
        config: const GamePerfProfile(
          vramLimitMb: 6144,
          customEnv: {
            'DXVK_CONFIG': 'dxgi.maxDeviceMemory=12288',
            'override_vram_size': '12288',
          },
        ),
        readCpuTopology: () async => topology,
        exeRunner: '',
      );
      expect(
        prepared.launchSpec.environment['DXVK_CONFIG'],
        'dxgi.maxDeviceMemory=12288',
      );
      expect(prepared.launchSpec.environment['override_vram_size'], '12288');
    });

    test('forwards VRAM env via --env= for flatpak run', () async {
      final game = _game(
        'flatpak:org.example.Game',
        const ApplicationLaunchSpec(
          executable: 'flatpak',
          arguments: ['run', 'org.example.Game'],
        ),
      );
      final prepared = await applyLaunchConfig(
        game,
        prepareEnhancements: (app) async => app,
        config: const GamePerfProfile(vramLimitMb: 4096),
        readCpuTopology: () async => topology,
        exeRunner: '',
      );
      expect(prepared.launchSpec.arguments, [
        'run',
        '--env=DXVK_CONFIG=dxgi.maxDeviceMemory=4096;dxgi.maxSharedMemory=2048',
        '--env=override_vram_size=4096',
        'org.example.Game',
      ]);
      expect(prepared.launchSpec.environment['override_vram_size'], '4096');
    });

    test(
      'customEnv takes precedence over vramLimitMb even in Flatpak --env= args',
      () async {
        final game = _game(
          'flatpak:org.example.Game',
          const ApplicationLaunchSpec(
            executable: '/usr/bin/flatpak',
            arguments: ['run', 'org.example.Game'],
          ),
        );
        final prepared = await applyLaunchConfig(
          game,
          prepareEnhancements: (app) async => app,
          config: const GamePerfProfile(
            vramLimitMb: 4096,
            customEnv: {'override_vram_size': '12288', 'FOO': 'bar'},
          ),
          readCpuTopology: () async => topology,
          exeRunner: '',
        );
        expect(prepared.launchSpec.arguments, [
          'run',
          '--env=DXVK_CONFIG=dxgi.maxDeviceMemory=4096;dxgi.maxSharedMemory=2048',
          '--env=override_vram_size=12288',
          'org.example.Game',
        ]);
        expect(prepared.launchSpec.environment['override_vram_size'], '12288');
        expect(prepared.launchSpec.environment['FOO'], 'bar');
      },
    );

    test(
      'injects Flatpak --env= args even when wrapped by an enhancement wrapper',
      () async {
        final game = _game(
          'flatpak:org.example.Game',
          const ApplicationLaunchSpec(
            executable: '/usr/bin/flatpak',
            arguments: ['run', 'org.example.Game'],
          ),
        );
        final prepared = await applyLaunchConfig(
          game,
          prepareEnhancements: (app) async => app.withLaunchSpec(
            app.launchSpec.copyWith(
              executable: 'mako-launch',
              arguments: [
                app.launchSpec.executable,
                ...app.launchSpec.arguments,
              ],
            ),
          ),
          config: const GamePerfProfile(vramLimitMb: 4096),
          readCpuTopology: () async => topology,
          exeRunner: '',
        );
        expect(prepared.launchSpec.executable, 'mako-launch');
        expect(prepared.launchSpec.arguments, [
          '/usr/bin/flatpak',
          'run',
          '--env=DXVK_CONFIG=dxgi.maxDeviceMemory=4096;dxgi.maxSharedMemory=2048',
          '--env=override_vram_size=4096',
          'org.example.Game',
        ]);
      },
    );
  });

  group('GamePerfProfile new tuning fields', () {
    test('JSON roundtrip, over, withField, copy helpers, equality', () {
      const full = GamePerfProfile(
        vramLimitMb: 6144,
        tdpBoostCapped: true,
        tdpSpptWatts: 20,
        tdpFpptWatts: 25,
        thermalLimitC: 85,
        cpuMaxFreqMhz: 3200,
        gpuClockMinMhz: 1200,
        autoTdpEnabled: true,
        autoTdpMinWatts: 8,
        enhancements: {'mako': 'on'},
        customRunner: 'umu-run',
        customEnv: {'FOO': 'bar'},
      );
      final decoded = GamePerfProfile.fromJson(full.toJson());
      expect(decoded, full);
      expect(decoded.hashCode, full.hashCode);

      const child = GamePerfProfile(vramLimitMb: 0, thermalLimitC: 80);
      final merged = child.over(full);
      expect(merged.vramLimitMb, 0);
      expect(merged.thermalLimitC, 80);
      expect(merged.tdpBoostCapped, true);
      expect(merged.tdpSpptWatts, 20);
      expect(merged.tdpFpptWatts, 25);
      expect(merged.cpuMaxFreqMhz, 3200);
      expect(merged.gpuClockMinMhz, 1200);
      expect(merged.autoTdpEnabled, true);
      expect(merged.autoTdpMinWatts, 8);

      final cleared = full
          .withField(PerfField.cpuMaxFreqMhz, null)
          .withEnabled(enabled: false)
          .withoutEnhancement('mako')
          .withCustomRunner('proton')
          .withCustomEnv(const {'BAR': 'baz'});
      expect(cleared.cpuMaxFreqMhz, isNull);
      expect(cleared.enabled, isFalse);
      expect(cleared.vramLimitMb, 6144);
      expect(cleared.autoTdpEnabled, isTrue);
      expect(cleared.gpuClockMinMhz, 1200);
      expect(cleared.tdpSpptWatts, 20);
      expect(cleared.tdpFpptWatts, 25);
      expect(cleared.thermalLimitC, 85);
      expect(cleared.autoTdpMinWatts, 8);
      expect(cleared.tdpBoostCapped, isTrue);
    });
  });

  group('PerfWriter & PerfProfileApplier hardware tuning', () {
    test(
      'writes cpuMaxFreqMhz, apuPower (capped & explicit), gpuClockRange',
      () async {
        final log = <String>[];
        final cpuFreq = _FakeCpuFreq(
          log,
          range: const CpuFreqRange(
            minMhz: 400,
            maxMhz: 5100,
            currentMaxMhz: 5100,
          ),
        );
        final apuPower = _FakeApuPower(
          log,
          limits: const ApuPowerLimits(
            splWatts: 15,
            spptWatts: 25,
            fpptWatts: 30,
            thermalLimitC: 95,
          ),
        );
        final gpuRange = _FakeGpuClockRange(
          log,
          bounds: const GpuClockBounds(minMhz: 800, maxMhz: 2700),
        );
        final quick = _FakeQuick(log);
        final writer = PerfWriter(
          display: const UnsupportedDisplayPerf(),
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          epp: null,
          cpuFreq: cpuFreq,
          apuPower: apuPower,
          gpuClockRange: gpuRange,
          delay: (_) async {},
        );

        final baseline = await writer.readBaseline();
        expect(baseline.cpuMaxFreqMhz, 0);
        expect(baseline.tdpSpptWatts, 25);
        expect(baseline.tdpFpptWatts, 30);
        expect(baseline.thermalLimitC, 95);
        expect(baseline.gpuClockMinMhz, isNull);

        // Boost capped derives sPPT=SPL+2, fPPT=SPL+5; gpuClockMinMhz uses range.
        const cappedProfile = GamePerfProfile(
          tdpWatts: 15,
          tdpBoostCapped: true,
          thermalLimitC: 85,
          cpuMaxFreqMhz: 3200,
          gpuClockMinMhz: 1000,
          gpuClockMhz: 2000,
          vramLimitMb: 6144,
          autoTdpEnabled: true,
          autoTdpMinWatts: 8,
        );
        final failed = await writer.write(cappedProfile, cappedProfile.fields);
        expect(failed, isEmpty);
        expect(log, [
          'tdp:15',
          'apu:spl=null,sppt=17,fppt=20,temp=85',
          'gpurange:min=1000,max=2000',
          'cpufreq:3200',
        ]);

        // Restoring cpuMaxFreqMhz=0 and gpuClockMinMhz=null calls auto and
        // syncs steamos-manager via quick.setGpuClock(null).
        log.clear();
        const restoreProfile = GamePerfProfile(cpuMaxFreqMhz: 0);
        await writer.write(restoreProfile, {
          PerfField.cpuMaxFreqMhz,
          PerfField.gpuClockMinMhz,
        });
        expect(log, ['gpurange:min=auto,max=auto', 'gpu:null', 'cpufreq:auto']);
      },
    );

    test(
      'useGpuRange does not fire on unrelated fields and clamps min <= max',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log);
        final gpuRange = _FakeGpuClockRange(log);
        final writer = PerfWriter(
          display: const UnsupportedDisplayPerf(),
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          epp: null,
          gpuClockRange: gpuRange,
          delay: (_) async {},
        );

        const profile = GamePerfProfile(
          gpuClockMinMhz: 1800,
          gpuClockMhz: 1400,
          cpuBoost: true,
        );
        // Editing an unrelated field must not touch gpuClockRange.
        await writer.write(profile, {PerfField.cpuBoost});
        expect(log, isEmpty);

        // Writing GPU fields clamps min <= max (1800 -> 1400).
        await writer.write(profile, {
          PerfField.gpuClockMinMhz,
          PerfField.gpuClockMhz,
        });
        expect(log, ['gpurange:min=1400,max=1400']);
      },
    );

    test(
      'tdpBoostCapped without explicit tdpWatts uses hardware SPL and turning off restores baseline',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log)
          ..tdp = const TdpRange(min: 5, max: 30, current: 18);
        final apuPower = _FakeApuPower(
          log,
          limits: const ApuPowerLimits(
            splWatts: 18,
            spptWatts: 28,
            fpptWatts: 33,
            thermalLimitC: 95,
          ),
        );
        final writer = PerfWriter(
          display: const UnsupportedDisplayPerf(),
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          epp: null,
          apuPower: apuPower,
          delay: (_) async {},
        );
        final baseline = await writer.readBaseline();

        // tdpBoostCapped == true with tdpWatts == null reads SPL=18 -> 20/23.
        await writer.write(const GamePerfProfile(tdpBoostCapped: true), {
          PerfField.tdpBoostCapped,
        }, baseline: baseline);
        expect(log, ['apu:spl=null,sppt=20,fppt=23,temp=null']);

        // Turning tdpBoostCapped OFF restores baseline sPPT/fPPT (28/33).
        log.clear();
        await writer.write(const GamePerfProfile(tdpBoostCapped: false), {
          PerfField.tdpBoostCapped,
        }, baseline: baseline);
        expect(log, ['apu:spl=null,sppt=28,fppt=33,temp=null']);
      },
    );

    test(
      'applyHomeField preserves paired fields and updates sPPT/fPPT with tdpBoostCapped',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log);
        final apuPower = _FakeApuPower(
          log,
          limits: const ApuPowerLimits(
            splWatts: 15,
            spptWatts: 25,
            fpptWatts: 30,
          ),
        );
        final gpuRange = _FakeGpuClockRange(log);
        final applier = PerfProfileApplier(
          profiles: () async => const PerfProfiles(
            global: GamePerfProfile(
              tdpWatts: 15,
              tdpBoostCapped: true,
              gpuClockMinMhz: 1000,
              gpuClockMhz: 1800,
            ),
          ),
          display: const UnsupportedDisplayPerf(),
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          apuPower: apuPower,
          gpuClockRange: gpuRange,
          delay: (_) async {},
        );

        // Editing gpuClockMhz at Home preserves gpuClockMinMhz=1000.
        await applier.applyHomeField(PerfField.gpuClockMhz, 2000);
        expect(log, ['gpurange:min=1000,max=2000']);

        // Editing tdpWatts at Home also updates sPPT/fPPT because tdpBoostCapped is true.
        log.clear();
        await applier.applyHomeField(PerfField.tdpWatts, 20);
        expect(log, ['tdp:20', 'apu:spl=null,sppt=22,fppt=25,temp=null']);
      },
    );

    test(
      'reapply updates sPPT/fPPT when tdpWatts switches from non-custom profile',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log)..profile = 'balanced';
        final apuPower = _FakeApuPower(
          log,
          limits: const ApuPowerLimits(
            splWatts: 15,
            spptWatts: 25,
            fpptWatts: 30,
          ),
        );
        var currentProfiles = const PerfProfiles(
          apps: {'g1': GamePerfProfile(tdpBoostCapped: true)},
        );
        final applier = PerfProfileApplier(
          profiles: () async => currentProfiles,
          display: const UnsupportedDisplayPerf(),
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          apuPower: apuPower,
          delay: (_) async {},
        );

        await applier.apply('g1');
        log.clear();

        // Now update tdpWatts to 20 while still in balanced profile.
        currentProfiles = const PerfProfiles(
          apps: {'g1': GamePerfProfile(tdpWatts: 20, tdpBoostCapped: true)},
        );
        await applier.reapply('g1', fields: {PerfField.tdpWatts});
        expect(log, [
          'prof:custom',
          'tdp:20',
          'apu:spl=null,sppt=22,fppt=25,temp=null',
        ]);
      },
    );

    test(
      'falls back to quick.setGpuClock when only gpuClockMhz is set',
      () async {
        final log = <String>[];
        final quick = _FakeQuick(log);
        final gpuRange = _FakeGpuClockRange(log);
        final applier = PerfProfileApplier(
          profiles: () async => const PerfProfiles(
            apps: {'g1': GamePerfProfile(gpuClockMhz: 1600)},
          ),
          display: const UnsupportedDisplayPerf(),
          quick: quick,
          overlay: const UnsupportedPerfOverlay(),
          gpuClockRange: gpuRange,
          delay: (_) async {},
        );
        final failed = await applier.apply('g1');
        expect(failed, isEmpty);
        expect(log, ['gpu:1600']);
      },
    );
  });
}
