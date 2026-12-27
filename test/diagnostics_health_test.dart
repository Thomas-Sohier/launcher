import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/application/linux_system_health.dart';
import 'package:switch_launcher/src/features/diagnostics/application/system_health_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeHealthPort implements SystemHealthPort {
  _FakeHealthPort(this.items);

  List<HealthCheckItem> items;
  int calls = 0;

  @override
  Future<List<HealthCheckItem>> runChecks() async {
    calls++;
    return items;
  }
}

void main() {
  group('LinuxSystemHealth', () {
    test('reports all 8 checks ok on a healthy gamescope system', () async {
      final commands = <List<String>>[];
      final health = LinuxSystemHealth(
        isInputPlumberAvailable: () => true,
        environment: const {
          'GAMESCOPE_WAYLAND_DISPLAY': 'gamescope-0',
          'HOME': '/home/deck',
          'PATH': '/usr/bin:/usr/local/bin',
        },
        fileExists: (path) async =>
            path == '/usr/bin/umu-run' ||
            path == '/home/deck/.local/bin/mako-launch',
        readFile: (path) async => path.endsWith('cgroup.controllers')
            ? 'cpuset cpu io memory hugetlb pids\n'
            : null,
        directoryHasEntries: (_) async => true,
        runner: (exe, args) async {
          commands.add([exe, ...args]);
          return switch (exe) {
            'nmcli' => ProcessResult(0, 0, 'connected\n', ''),
            'upower' => ProcessResult(0, 0, 'UPower client version 1.90\n', ''),
            'df' => ProcessResult(
              0,
              0,
              'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
                  '/dev/nvme0n1p1 100000000 50000000 50000000 50% /\n',
              '',
            ),
            _ => ProcessResult(0, 1, '', 'unexpected'),
          };
        },
      );

      final items = await health.runChecks();
      expect(items, hasLength(8));
      expect(items.map((i) => i.id).toList(), [
        'inputplumber',
        'compositor',
        'network_manager',
        'upower',
        'umu_run',
        'mako',
        'cgroup_memory',
        'storage',
      ]);
      for (final item in items) {
        expect(item.status, HealthStatus.ok, reason: '${item.id} should be ok');
        // No raw OS path leaks into the contract.
        expect(item.detail ?? '', isNot(contains('/')));
      }
      expect(items[1].detail, 'gamescope');
      expect(items[7].detail, contains('50%'));
      expect(
        commands,
        containsAll([
          ['nmcli', 'general', 'status'],
          ['upower', '--version'],
          ['df', '-P', '-k', '/'],
        ]),
      );
    });

    test(
      'detects Sway, sysfs UPower fallback, and warning/unavailable states',
      () async {
        final health = LinuxSystemHealth(
          isInputPlumberAvailable: () => false,
          environment: const {
            'SWAYSOCK': '/run/user/1000/sway-ipc.sock',
            'PATH': '/usr/bin',
          },
          fileExists: (_) async => false,
          readFile: (path) async =>
              path.endsWith('cgroup.controllers') ? 'cpu io pids\n' : null,
          directoryHasEntries: (path) async => path.endsWith('power_supply'),
          runner: (exe, args) async {
            if (exe == 'nmcli') {
              return ProcessResult(0, 1, '', 'NetworkManager is not running');
            }
            if (exe == 'upower') {
              throw const ProcessException('upower', [
                '--version',
              ], 'not found');
            }
            if (exe == 'df') {
              // 8% free (below 10% threshold even though > 5 GB).
              return ProcessResult(
                0,
                0,
                'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
                    '/dev/sda1 100000000 92000000 8000000 92% /\n',
                '',
              );
            }
            return ProcessResult(0, 1, '', '');
          },
        );

        final items = {for (final i in await health.runChecks()) i.id: i};
        expect(items['inputplumber']!.status, HealthStatus.unavailable);
        expect(items['compositor']!.status, HealthStatus.ok);
        expect(items['compositor']!.detail, 'Sway');
        expect(items['network_manager']!.status, HealthStatus.warning);
        expect(items['upower']!.status, HealthStatus.ok);
        expect(items['upower']!.detail, 'Sysfs');
        expect(items['umu_run']!.status, HealthStatus.unavailable);
        expect(items['mako']!.status, HealthStatus.unavailable);
        expect(items['cgroup_memory']!.status, HealthStatus.warning);
        expect(items['storage']!.status, HealthStatus.warning);
      },
    );

    test(
      'flags storage warning below 5 GB even when > 10% free, and errors on df failure',
      () async {
        final lowSpace = LinuxSystemHealth(
          environment: const {},
          fileExists: (_) async => false,
          readFile: (_) async => null,
          directoryHasEntries: (_) async => false,
          runner: (exe, args) async {
            if (exe == 'df') {
              // 4 GiB free out of 20 GiB = 20% free, but < 5 GB.
              return ProcessResult(
                0,
                0,
                'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
                    '/dev/sda1 20971520 16777216 4194304 80% /\n',
                '',
              );
            }
            throw ProcessException(exe, args, 'missing');
          },
        );
        final lowItems = {for (final i in await lowSpace.runChecks()) i.id: i};
        expect(lowItems['compositor']!.status, HealthStatus.warning);
        expect(lowItems['network_manager']!.status, HealthStatus.unavailable);
        expect(lowItems['upower']!.status, HealthStatus.unavailable);
        expect(lowItems['cgroup_memory']!.status, HealthStatus.unavailable);
        expect(lowItems['storage']!.status, HealthStatus.warning);

        final failedDf = LinuxSystemHealth(
          environment: const {},
          fileExists: (_) async => false,
          readFile: (_) async => null,
          directoryHasEntries: (_) async => false,
          runner: (exe, args) async => ProcessResult(0, 1, '', 'df failed'),
        );
        final errItems = {for (final i in await failedDf.runChecks()) i.id: i};
        expect(errItems['storage']!.status, HealthStatus.error);
      },
    );
  });

  test('UnsupportedSystemHealth returns empty list', () async {
    expect(await const UnsupportedSystemHealth().runChecks(), isEmpty);
  });

  test('systemHealthProvider runs checks and supports refresh()', () async {
    final port = _FakeHealthPort(const [
      HealthCheckItem(
        id: 'compositor',
        labelKey: 'Compositor',
        status: HealthStatus.ok,
        detail: 'gamescope',
      ),
    ]);
    final container = ProviderContainer(
      overrides: [systemHealthPortProvider.overrideWithValue(port)],
    );
    addTearDown(container.dispose);

    final initial = await container.read(systemHealthProvider.future);
    expect(initial, hasLength(1));
    expect(port.calls, 1);

    port.items = const [
      HealthCheckItem(
        id: 'compositor',
        labelKey: 'Compositor',
        status: HealthStatus.warning,
        detail: 'Not detected',
      ),
    ];
    await container.read(systemHealthProvider.notifier).refresh();
    final updated = container.read(systemHealthProvider).value;
    expect(updated?.single.status, HealthStatus.warning);
    expect(port.calls, 2);
  });

  testWidgets('HealthPage renders all health statuses cleanly', (tester) async {
    const items = [
      HealthCheckItem(
        id: 'inputplumber',
        labelKey: 'InputPlumber',
        status: HealthStatus.ok,
        detail: 'Active',
      ),
      HealthCheckItem(
        id: 'storage',
        labelKey: 'Storage',
        status: HealthStatus.warning,
        detail: '3.2 GB free (8%)',
      ),
      HealthCheckItem(
        id: 'mako',
        labelKey: 'MAKO',
        status: HealthStatus.unavailable,
        detail: 'Not installed',
      ),
      HealthCheckItem(
        id: 'other',
        labelKey: 'Storage',
        status: HealthStatus.error,
        detail: 'Unavailable',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
          strings: const AppStrings('en'),
          assetsRoot: '',
          child: const LauncherStyleScope.settings(
            child: Scaffold(
              body: HealthPage(selectedIndex: 0, fixedItems: items),
            ),
          ),
        ),
      ),
    );
    expect(find.text('System health'), findsOneWidget);
    expect(find.text('InputPlumber'), findsOneWidget);
    // The state of the first service, and the detail it gave.
    expect(find.text('Active'), findsNWidgets(2));
    expect(find.text('Warning'), findsOneWidget);
    expect(find.text('Error'), findsOneWidget);
  });
}
