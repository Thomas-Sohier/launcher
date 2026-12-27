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
      expect(items.map((i) => i.service).toList(), HealthService.values);
      for (final item in items) {
        expect(
          item.status,
          HealthStatus.ok,
          reason: '${item.service.name} should be ok',
        );
        // No raw OS path leaks into the contract.
        if (item.detail case HealthNameDetail(:final name)) {
          expect(name, isNot(contains('/')));
        }
      }
      expect(items.map((i) => i.detail).toList(), const [
        HealthStateDetail(HealthState.active),
        HealthNameDetail('gamescope'),
        HealthStateDetail(HealthState.available),
        HealthStateDetail(HealthState.available),
        HealthStateDetail(HealthState.detected),
        HealthStateDetail(HealthState.detected),
        HealthStateDetail(HealthState.enabled),
        HealthFreeSpace(freeBytes: 51200000000, freePercent: 50),
      ]);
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

        final items = {for (final i in await health.runChecks()) i.service: i};
        expect(
          items[HealthService.inputPlumber]!.status,
          HealthStatus.unavailable,
        );
        expect(items[HealthService.compositor]!.status, HealthStatus.ok);
        expect(
          items[HealthService.compositor]!.detail,
          const HealthNameDetail('Sway'),
        );
        expect(
          items[HealthService.networkManager]!.status,
          HealthStatus.warning,
        );
        expect(items[HealthService.uPower]!.status, HealthStatus.ok);
        expect(
          items[HealthService.uPower]!.detail,
          const HealthNameDetail('Sysfs'),
        );
        expect(items[HealthService.umuRun]!.status, HealthStatus.unavailable);
        expect(items[HealthService.mako]!.status, HealthStatus.unavailable);
        expect(items[HealthService.memoryCgroup]!.status, HealthStatus.warning);
        expect(items[HealthService.storage]!.status, HealthStatus.warning);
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
        final lowItems = {
          for (final i in await lowSpace.runChecks()) i.service: i,
        };
        expect(
          lowItems[HealthService.compositor]!.status,
          HealthStatus.warning,
        );
        expect(
          lowItems[HealthService.networkManager]!.status,
          HealthStatus.unavailable,
        );
        expect(
          lowItems[HealthService.uPower]!.status,
          HealthStatus.unavailable,
        );
        expect(
          lowItems[HealthService.memoryCgroup]!.status,
          HealthStatus.unavailable,
        );
        expect(lowItems[HealthService.storage]!.status, HealthStatus.warning);

        final failedDf = LinuxSystemHealth(
          environment: const {},
          fileExists: (_) async => false,
          readFile: (_) async => null,
          directoryHasEntries: (_) async => false,
          runner: (exe, args) async => ProcessResult(0, 1, '', 'df failed'),
        );
        final errItems = {
          for (final i in await failedDf.runChecks()) i.service: i,
        };
        expect(errItems[HealthService.storage]!.status, HealthStatus.error);
      },
    );
  });

  test('UnsupportedSystemHealth returns empty list', () async {
    expect(await const UnsupportedSystemHealth().runChecks(), isEmpty);
  });

  test('systemHealthProvider runs checks and supports refresh()', () async {
    final port = _FakeHealthPort(const [
      HealthCheckItem(
        service: HealthService.compositor,
        status: HealthStatus.ok,
        detail: HealthNameDetail('gamescope'),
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
        service: HealthService.compositor,
        status: HealthStatus.warning,
        detail: HealthStateDetail(HealthState.notDetected),
      ),
    ];
    await container.read(systemHealthProvider.notifier).refresh();
    final updated = container.read(systemHealthProvider).value;
    expect(updated?.single.status, HealthStatus.warning);
    expect(port.calls, 2);
  });

  for (final (language, title, warning, error, active, storage, lines) in [
    (
      'en',
      'System health',
      'Warning',
      'Error',
      'Active',
      '3.2 GB free (8%)',
      ['Storage', 'Memory cgroup', 'Disabled', 'Not installed'],
    ),
    (
      'fr',
      'État du système',
      'Avertissement',
      'Erreur',
      'Actif',
      '3,2 Go libres (8 %)',
      ['Stockage', 'Cgroup mémoire', 'Désactivé', 'Non installé'],
    ),
  ]) {
    testWidgets('HealthPage words all health statuses in $language', (
      tester,
    ) async {
      const items = [
        HealthCheckItem(
          service: HealthService.inputPlumber,
          status: HealthStatus.ok,
          detail: HealthStateDetail(HealthState.active),
        ),
        HealthCheckItem(
          service: HealthService.storage,
          status: HealthStatus.warning,
          detail: HealthFreeSpace(freeBytes: 3200000000, freePercent: 8),
        ),
        HealthCheckItem(
          service: HealthService.mako,
          status: HealthStatus.unavailable,
          detail: HealthStateDetail(HealthState.notInstalled),
        ),
        HealthCheckItem(
          service: HealthService.memoryCgroup,
          status: HealthStatus.error,
          detail: HealthStateDetail(HealthState.disabled),
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
              strings: AppStrings(language),
              assetsRoot: '',
              child: const LauncherStyleScope.settings(
                child: Scaffold(
                  body: HealthPage(selectedIndex: 0, fixedItems: items),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      expect(find.text('InputPlumber'), findsOneWidget);
      // The state of the first service, and the detail it gave.
      expect(find.text(active), findsNWidgets(2));
      expect(find.text(warning), findsOneWidget);
      expect(find.text(error), findsOneWidget);
      expect(find.text(storage), findsOneWidget);
      for (final line in lines) {
        expect(find.text(line), findsOneWidget);
      }
    });
  }
}
