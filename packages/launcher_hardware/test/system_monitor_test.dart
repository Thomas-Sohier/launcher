import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:test/test.dart';

void main() {
  test('parseProcStat computes aggregate and per-core deltas', () {
    const first = '''
cpu  100 0 50 850 0 0 0 0 0 0
cpu0 60 0 20 420 0 0 0 0 0 0
cpu1 40 0 30 430 0 0 0 0 0 0
intr 12345
''';
    const second = '''
cpu  200 0 100 1700 0 0 0 0 0 0
cpu0 110 0 70 820 0 0 0 0 0 0
cpu1 90 0 30 880 0 0 0 0 0 0
''';
    final s1 = parseProcStat(first);
    final s2 = parseProcStat(second);
    expect(s1.aggregate, isNotNull);
    expect(s1.cores, hasLength(2));
    expect(computeCpuUsage(s1.aggregate!, s2.aggregate!), 15);
    expect(computeCpuUsage(s1.cores[0]!, s2.cores[0]!), 20);
    expect(computeCpuUsage(s1.cores[1]!, s2.cores[1]!), 10);
  });

  test('parseCpuList parses ranges and comma-separated indices', () {
    expect(parseCpuList('0-3\n'), [0, 1, 2, 3]);
    expect(parseCpuList('0-1,4,6-7\n'), [0, 1, 4, 6, 7]);
    expect(parseCpuList(''), isEmpty);
  });

  test('LinuxSystemMonitor marks offline present CPUs as null', () async {
    var statStep = 0;
    final monitor = LinuxSystemMonitor(
      readFile: (path) async {
        if (path == '/sys/devices/system/cpu/present') return '0-3\n';
        if (path == '/proc/stat') {
          statStep++;
          if (statStep == 1) {
            return 'cpu 100 0 0 900 0\ncpu0 50 0 0 450 0\ncpu1 50 0 0 450 0\n';
          }
          return 'cpu 250 0 0 1250 0\ncpu0 150 0 0 600 0\ncpu1 100 0 0 650 0\n';
        }
        return null;
      },
      listDirs: (_) async => const [],
    );

    await monitor.read();
    final second = await monitor.read();
    expect(second, isNotNull);
    expect(second!.corePercents, [40, 20, null, null]);
    expect(second.onlineCoreCount, 2);
    expect(second.totalCoreCount, 4);
  });

  test('parseProcMeminfo returns used and total bytes', () {
    const raw = '''
MemTotal:       16384000 kB
MemFree:         2048000 kB
MemAvailable:    8192000 kB
''';
    final mem = parseProcMeminfo(raw);
    expect(mem, isNotNull);
    expect(mem!.totalBytes, 16384000 * 1024);
    expect(mem.usedBytes, 8192000 * 1024);
  });

  test('parseAmdgpuSclk finds the active clock marked with asterisk', () {
    const raw = '''
0: 800Mhz
1: 1400Mhz *
2: 2700Mhz
''';
    expect(parseAmdgpuSclk(raw), 1400);
    expect(parseAmdgpuSclk('0: 800Mhz\n'), isNull);
  });

  test(
    'LinuxSystemMonitor gathers stat, meminfo, drm and hwmon fixtures',
    () async {
      var statStep = 0;
      final files = <String, String>{
        '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 10000000 kB\n',
        '/sys/class/drm/card0/device/gpu_busy_percent': '62\n',
        '/sys/class/drm/card0/device/mem_info_vram_used': '2147483648\n',
        '/sys/class/drm/card0/device/mem_info_vram_total': '4294967296\n',
        '/sys/class/drm/card0/device/pp_dpm_sclk': '0: 800Mhz\n1: 1800Mhz *\n',
        '/sys/class/hwmon/hwmon1/name': 'k10temp\n',
        '/sys/class/hwmon/hwmon1/temp1_input': '68400\n',
        '/sys/class/hwmon/hwmon2/name': 'amdgpu\n',
        '/sys/class/hwmon/hwmon2/temp1_input': '61200\n',
        '/sys/class/hwmon/hwmon2/power1_average': '15500000\n',
        '/sys/class/hwmon/hwmon2/fan1_input': '3100\n',
      };
      final monitor = LinuxSystemMonitor(
        readFile: (path) async {
          if (path == '/proc/stat') {
            statStep++;
            if (statStep == 1) {
              return 'cpu 100 0 0 900 0\ncpu0 50 0 0 450 0\ncpu1 50 0 0 450 0\n';
            }
            return 'cpu 250 0 0 1250 0\ncpu0 150 0 0 600 0\ncpu1 100 0 0 650 0\n';
          }
          return files[path];
        },
        listDirs: (path) async => switch (path) {
          '/sys/class/drm' => ['/sys/class/drm/card0'],
          '/sys/class/hwmon' => [
            '/sys/class/hwmon/hwmon1',
            '/sys/class/hwmon/hwmon2',
          ],
          _ => const [],
        },
      );

      final first = await monitor.read();
      expect(first, isNotNull);
      expect(first!.cpuPercent, isNull); // delta needs 2 reads
      expect(first.gpuPercent, 62);
      expect(first.gpuClockMhz, 1800);
      expect(first.vramUsedBytes, 2147483648);
      expect(first.vramTotalBytes, 4294967296);
      expect(first.cpuTempC, 68);
      expect(first.gpuTempC, 61);
      expect(first.apuPowerWatts, closeTo(15.5, 0.01));
      expect(first.fanRpm, 3100);

      final second = await monitor.read();
      expect(second!.cpuPercent, 30);
      expect(second.corePercents, [40, 20]);
      expect(second.ramUsedBytes, 6000000 * 1024);
      expect(second.ramTotalBytes, 16000000 * 1024);
    },
  );

  test(
    'LinuxSystemMonitor picks APU amdgpu (vddnb) when an external AMD GPU is present',
    () async {
      final files = <String, String>{
        '/sys/class/hwmon/hwmon1/name': 'amdgpu\n',
        '/sys/class/hwmon/hwmon1/temp1_input': '42000\n',
        '/sys/class/hwmon/hwmon1/power1_average': '85000000\n',
        '/sys/class/hwmon/hwmon2/name': 'amdgpu\n',
        '/sys/class/hwmon/hwmon2/in1_label': 'vddnb\n',
        '/sys/class/hwmon/hwmon2/temp1_input': '67000\n',
        '/sys/class/hwmon/hwmon2/power1_average': '14500000\n',
      };
      final monitor = LinuxSystemMonitor(
        readFile: (path) async => files[path],
        listDirs: (path) async => path == '/sys/class/hwmon'
            ? const ['/sys/class/hwmon/hwmon1', '/sys/class/hwmon/hwmon2']
            : const [],
      );
      final reading = await monitor.read();
      expect(reading, isNotNull);
      expect(reading!.gpuTempC, 67);
      expect(reading.apuPowerWatts, closeTo(14.5, 0.01));
    },
  );

  test(
    'LinuxSystemMonitor prefers active non-zero fan across hwmon channels',
    () async {
      final files = <String, String>{
        '/sys/class/hwmon/hwmon1/name': 'amdgpu\n',
        '/sys/class/hwmon/hwmon1/fan1_input': '0\n',
        '/sys/class/hwmon/hwmon9/name': 'lenovo_wmi_other\n',
        '/sys/class/hwmon/hwmon9/fan1_input': '3374\n',
        '/sys/class/hwmon/hwmon9/fan2_input': '0\n',
      };
      final monitor = LinuxSystemMonitor(
        readFile: (path) async => files[path],
        listDirs: (path) async => path == '/sys/class/hwmon'
            ? const ['/sys/class/hwmon/hwmon1', '/sys/class/hwmon/hwmon9']
            : const [],
      );
      final reading = await monitor.read();
      expect(reading, isNotNull);
      expect(reading!.fanRpm, 3374);
    },
  );

  test('LinuxSystemMonitor reads fan2_input when fan1_input is 0', () async {
    final files = <String, String>{
      '/sys/class/hwmon/hwmon4/name': 'ec_fan\n',
      '/sys/class/hwmon/hwmon4/fan1_input': '0\n',
      '/sys/class/hwmon/hwmon4/fan2_input': '2850\n',
    };
    final monitor = LinuxSystemMonitor(
      readFile: (path) async => files[path],
      listDirs: (path) async => path == '/sys/class/hwmon'
          ? const ['/sys/class/hwmon/hwmon4']
          : const [],
    );
    final reading = await monitor.read();
    expect(reading, isNotNull);
    expect(reading!.fanRpm, 2850);
  });

  test('UnsupportedSystemMonitor returns null', () async {
    const port = UnsupportedSystemMonitor();
    expect(await port.read(), isNull);
    port.reset();
  });

  test('translateUPower extracts EnergyRate as powerWatts', () {
    final status = translateUPower({
      'IsPresent': true,
      'Type': 2,
      'Percentage': 64.2,
      'State': 2,
      'TimeToEmpty': 7800,
      'EnergyRate': 18.4,
    });
    expect(status, isNotNull);
    expect(status!.powerWatts, closeTo(18.4, 0.001));
  });

  group('GPU dynamic memory (VRAM + GTT)', () {
    const mib = 1024 * 1024;
    const gib = 1024 * mib;

    test(
      'APU in BIOS Auto mode (512 MiB VRAM + 8 GiB GTT) reports dynamic GPU memory',
      () async {
        const vramUsed = 500 * mib;
        const vramTotal = 512 * mib;
        const gttUsed = 3 * gib;
        const gttTotal = 8 * gib;
        final files = <String, String>{
          '/sys/class/drm/card0/device/mem_info_vram_used': '$vramUsed\n',
          '/sys/class/drm/card0/device/mem_info_vram_total': '$vramTotal\n',
          '/sys/class/drm/card0/device/mem_info_gtt_used': '$gttUsed\n',
          '/sys/class/drm/card0/device/mem_info_gtt_total': '$gttTotal\n',
        };
        final monitor = LinuxSystemMonitor(
          readFile: (path) async => files[path],
          listDirs: (path) async => path == '/sys/class/drm'
              ? const ['/sys/class/drm/card0']
              : const [],
        );

        final reading = await monitor.read();
        expect(reading, isNotNull);
        expect(reading!.vramUsedBytes, vramUsed);
        expect(reading.vramTotalBytes, vramTotal);
        expect(reading.gttUsedBytes, gttUsed);
        expect(reading.gttTotalBytes, gttTotal);
        expect(reading.usesDynamicGpuMemory, isTrue);
        expect(reading.effectiveVramUsedBytes, vramUsed + gttUsed);
        expect(reading.effectiveVramTotalBytes, vramTotal + gttTotal);
      },
    );

    test(
      'APU with fixed UMA (4 GiB or 6 GiB VRAM + 8 GiB GTT) does not use dynamic GPU memory',
      () async {
        for (final vramTotal in const [4 * gib, 6 * gib]) {
          const vramUsed = 2 * gib;
          const gttUsed = 1 * gib;
          const gttTotal = 8 * gib;
          final files = <String, String>{
            '/sys/class/drm/card0/device/mem_info_vram_used': '$vramUsed\n',
            '/sys/class/drm/card0/device/mem_info_vram_total': '$vramTotal\n',
            '/sys/class/drm/card0/device/mem_info_gtt_used': '$gttUsed\n',
            '/sys/class/drm/card0/device/mem_info_gtt_total': '$gttTotal\n',
          };
          final monitor = LinuxSystemMonitor(
            readFile: (path) async => files[path],
            listDirs: (path) async => path == '/sys/class/drm'
                ? const ['/sys/class/drm/card0']
                : const [],
          );

          final reading = await monitor.read();
          expect(reading, isNotNull);
          expect(reading!.usesDynamicGpuMemory, isFalse);
          expect(reading.effectiveVramUsedBytes, vramUsed);
          expect(reading.effectiveVramTotalBytes, vramTotal);
        }
      },
    );

    test(
      'discrete GPU (8 GiB VRAM + 8 GiB GTT) does not use dynamic GPU memory',
      () {
        final telemetry = SystemTelemetry(
          vramUsedBytes: 5 * gib,
          vramTotalBytes: 8 * gib,
          gttUsedBytes: 512 * mib,
          gttTotalBytes: 8 * gib,
        );
        expect(telemetry.usesDynamicGpuMemory, isFalse);
        expect(telemetry.effectiveVramUsedBytes, 5 * gib);
        expect(telemetry.effectiveVramTotalBytes, 8 * gib);
      },
    );

    test('missing GTT files gracefully fall back to VRAM only', () async {
      const vramUsed = 480 * mib;
      const vramTotal = 512 * mib;
      final files = <String, String>{
        '/sys/class/drm/card0/device/mem_info_vram_used': '$vramUsed\n',
        '/sys/class/drm/card0/device/mem_info_vram_total': '$vramTotal\n',
      };
      final monitor = LinuxSystemMonitor(
        readFile: (path) async => files[path],
        listDirs: (path) async => path == '/sys/class/drm'
            ? const ['/sys/class/drm/card0']
            : const [],
      );

      final reading = await monitor.read();
      expect(reading, isNotNull);
      expect(reading!.gttUsedBytes, isNull);
      expect(reading.gttTotalBytes, isNull);
      expect(reading.usesDynamicGpuMemory, isFalse);
      expect(reading.effectiveVramUsedBytes, vramUsed);
      expect(reading.effectiveVramTotalBytes, vramTotal);
    });

    test(
      'SystemTelemetry GTT fields affect hasAnyData, equality and hashCode',
      () {
        final onlyGtt = SystemTelemetry(
          gttUsedBytes: 1 * gib,
          gttTotalBytes: 8 * gib,
        );
        expect(onlyGtt.hasAnyData, isTrue);

        final a = SystemTelemetry(
          vramUsedBytes: 500 * mib,
          vramTotalBytes: 1 * gib,
          gttUsedBytes: 2 * gib,
          gttTotalBytes: 8 * gib,
        );
        final b = SystemTelemetry(
          vramUsedBytes: 500 * mib,
          vramTotalBytes: 1 * gib,
          gttUsedBytes: 2 * gib,
          gttTotalBytes: 8 * gib,
        );
        final c = SystemTelemetry(
          vramUsedBytes: 500 * mib,
          vramTotalBytes: 1 * gib,
          gttUsedBytes: 3 * gib,
          gttTotalBytes: 8 * gib,
        );
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a, isNot(equals(c)));
        expect(a.usesDynamicGpuMemory, isTrue);
        expect(a.effectiveVramUsedBytes, 500 * mib + 2 * gib);
        expect(a.effectiveVramTotalBytes, 9 * gib);

        final noUsed = SystemTelemetry(
          vramTotalBytes: 512 * mib,
          gttTotalBytes: 8 * gib,
        );
        expect(noUsed.usesDynamicGpuMemory, isTrue);
        expect(noUsed.effectiveVramUsedBytes, isNull);
        expect(noUsed.effectiveVramTotalBytes, 512 * mib + 8 * gib);
      },
    );
  });

  group('SystemTelemetry.resolveMemory', () {
    const mib = 1024 * 1024;
    const gib = 1024 * mib;

    // Legion Go 16 GiB APU in BIOS Auto mode:
    // MemTotal = 14.8 GiB, static VRAM = 512 MiB, GTT = 7.4 GiB.
    final legionGo = SystemTelemetry(
      ramUsedBytes: 5 * gib, // includes 2 GiB of GTT
      ramTotalBytes: 15155 * mib, // ~14.8 GiB
      vramUsedBytes: 400 * mib,
      vramTotalBytes: 512 * mib,
      gttUsedBytes: 2 * gib,
      gttTotalBytes: 7575 * mib, // ~7.4 GiB
    );
    const legionPool = 15155 * mib + 512 * mib; // ~15.3 GiB
    const legionHwVramMax = 512 * mib + 7575 * mib; // ~7.9 GiB

    test('unified APU without VRAM limit partitions pool and avoids GTT '
        'double-counting', () {
      final resolved = legionGo.resolveMemory();
      expect(resolved.isUnified, isTrue);
      expect(resolved.hasRam, isTrue);
      expect(resolved.hasVram, isTrue);
      expect(resolved.vramUsedBytes, 400 * mib + 2 * gib);
      expect(resolved.vramTotalBytes, legionHwVramMax);
      expect(resolved.ramUsedBytes, 3 * gib);
      expect(resolved.ramTotalBytes, legionPool - legionHwVramMax);
      expect(resolved.ramTotalBytes! + resolved.vramTotalBytes!, legionPool);
      expect(
        resolved.ramUsedBytes! + resolved.vramUsedBytes!,
        5 * gib + 400 * mib,
      );
    });

    test('unified APU with vramLimitMb applies cap and adjusts RAM total', () {
      final cap4g = legionGo.resolveMemory(vramLimitMb: 4096);
      expect(cap4g.vramTotalBytes, 4 * gib);
      expect(cap4g.ramTotalBytes, legionPool - 4 * gib);
      expect(cap4g.ramTotalBytes! + cap4g.vramTotalBytes!, legionPool);
      expect(cap4g.ramUsedBytes, 3 * gib);
      expect(cap4g.vramUsedBytes, 400 * mib + 2 * gib);

      final cap6g = legionGo.resolveMemory(vramLimitMb: 6144);
      expect(cap6g.vramTotalBytes, 6 * gib);
      expect(cap6g.ramTotalBytes, legionPool - 6 * gib);
      expect(cap6g.ramTotalBytes! + cap6g.vramTotalBytes!, legionPool);
    });

    test('unified APU clamps vramLimitMb above hardware GTT+VRAM ceiling', () {
      final cap10g = legionGo.resolveMemory(vramLimitMb: 10240);
      expect(cap10g.vramTotalBytes, legionHwVramMax);
      expect(cap10g.ramTotalBytes, legionPool - legionHwVramMax);
    });

    test('unified APU clamps RAM used at zero if GTT exceeds ramUsedBytes', () {
      final odd = SystemTelemetry(
        ramUsedBytes: 1 * gib,
        ramTotalBytes: 14 * gib,
        vramUsedBytes: 256 * mib,
        vramTotalBytes: 512 * mib,
        gttUsedBytes: 2 * gib,
        gttTotalBytes: 7 * gib,
      );
      expect(odd.resolveMemory().ramUsedBytes, 0);
    });

    test('discrete GPU or fixed UMA keeps disjoint totals and clamps cap', () {
      final fixed = SystemTelemetry(
        ramUsedBytes: 6 * gib,
        ramTotalBytes: 12 * gib,
        vramUsedBytes: 2 * gib,
        vramTotalBytes: 4 * gib,
        gttUsedBytes: 256 * mib,
        gttTotalBytes: 6 * gib,
      );
      final uncapped = fixed.resolveMemory();
      expect(uncapped.isUnified, isFalse);
      expect(uncapped.ramUsedBytes, 6 * gib);
      expect(uncapped.ramTotalBytes, 12 * gib);
      expect(uncapped.vramUsedBytes, 2 * gib);
      expect(uncapped.vramTotalBytes, 4 * gib);

      final lowerCap = fixed.resolveMemory(vramLimitMb: 3072);
      expect(lowerCap.vramTotalBytes, 3 * gib);
      expect(lowerCap.ramTotalBytes, 12 * gib);

      final higherCap = fixed.resolveMemory(vramLimitMb: 8192);
      expect(higherCap.vramTotalBytes, 4 * gib);
    });
  });
}
