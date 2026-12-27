import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_usage.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/linux/cgroup_usage.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/usage_port.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/usage_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

const _apps = '/user.slice/user@1000.service/app.slice';
const _game = '$_apps/switch_launcher-game-100-7.scope';
const _scope = ProcessScope.tree(100);
const _giga = 1024 * 1024 * 1024;

class _Usage implements UsagePort {
  ProcessUsage? next = const ProcessUsage(
    cpuTime: Duration.zero,
    memoryBytes: 2 * _giga,
  );
  int reads = 0;

  /// Holds the readings back until completed.
  Completer<void>? gate;

  @override
  int get processorCount => 4;

  @override
  Future<ProcessUsage?> read(ProcessScope scope) async {
    reads++;
    await gate?.future;
    return next;
  }
}

class _Perf extends PerfMenuNotifier {
  @override
  PerfMenuState build() => const PerfMenuState(appId: 'prey', appTitle: 'Prey');

  void open(String? appId) => state = PerfMenuState(appId: appId);
}

void main() {
  group('the cgroup accounts', () {
    late Directory root;
    late CgroupUsage usage;

    void write(String path, String content) => File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    void enter(int pid, String group) =>
        write('proc/$pid/cgroup', '0::$group\n');

    setUp(() {
      root = Directory.systemTemp.createTempSync('usage');
      usage = CgroupUsage(
        proc: ProcFs(root: '${root.path}/proc'),
        root: '${root.path}/cgroup',
        launcherPid: 1,
        processorCount: 8,
      );
      enter(1, '/user.slice/session-1.scope');
      enter(100, _game);
      write('cgroup$_game/cgroup.freeze', '0');
      write('cgroup$_game/cpu.stat', 'usage_usec 2500000\nuser_usec 1\n');
    });
    tearDown(() => root.deleteSync(recursive: true));

    test(
      'processor time, and memory without the inactive file cache',
      () async {
        write('cgroup$_game/memory.current', '1000000\n');
        write(
          'cgroup$_game/memory.stat',
          'anon 1\nfile 700000\ninactive_file 300000\nactive_file 400000\n',
        );
        final read = (await usage.read(_scope))!;
        expect(read.cpuTime, const Duration(milliseconds: 2500));
        expect(read.memoryBytes, 700000);
      },
    );

    test('no memory controller: no memory figure', () async {
      expect((await usage.read(_scope))!.memoryBytes, isNull);
    });

    test('still read once the first process has ended', () async {
      await usage.read(_scope);
      Directory('${root.path}/proc/100').deleteSync(recursive: true);
      expect(await usage.read(_scope), isNotNull);
    });

    test('nothing in a cgroup shared with the launcher', () async {
      enter(1, '$_game/launcher');
      expect(await usage.read(_scope), isNull);
    });

    test('nothing without a cgroup of its own', () async {
      enter(100, '/user.slice/session-1.scope');
      expect(await usage.read(_scope), isNull);
    });
  });

  group('the figures', () {
    late _Usage port;
    late DateTime now;
    ProcessScope? running;

    ProviderContainer container() {
      final container = ProviderContainer(
        overrides: [
          usagePortProvider.overrideWithValue(port),
          runningScopeProvider.overrideWithValue((_) => running),
          clockProvider.overrideWithValue(() => now),
          perfMenuProvider.overrideWith(_Perf.new),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    setUp(() {
      port = _Usage();
      now = DateTime(2026);
      running = _scope;
    });

    void spend(Duration cpu, {int? memory = 2 * _giga}) =>
        port.next = ProcessUsage(cpuTime: cpu, memoryBytes: memory);

    Future<void> second(WidgetTester tester) async {
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a share of all processors, from the second reading', (
      tester,
    ) async {
      final c = container();
      final subscription = c.listen(gameUsageProvider, (_, _) {});
      await tester.pump();
      expect(subscription.read(), const GameUsage(memoryBytes: 2 * _giga));

      spend(const Duration(seconds: 1));
      await second(tester);
      expect(subscription.read()!.cpuPercent, 25);

      // Paused: nothing spent is a figure, not a failure.
      await second(tester);
      expect(subscription.read()!.cpuPercent, 0);

      // The clock did not move.
      spend(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(subscription.read()!.cpuPercent, isNull);

      // The counter started again from zero.
      spend(Duration.zero);
      await second(tester);
      expect(subscription.read()!.cpuPercent, isNull);

      // Another game: its counter is not compared to the previous one.
      running = const ProcessScope.tree(200);
      spend(const Duration(seconds: 3));
      await second(tester);
      expect(subscription.read()!.cpuPercent, isNull);

      subscription.close();
      await tester.pump();
      final reads = port.reads;
      await tester.pump(const Duration(seconds: 5));
      expect(port.reads, reads);
    });

    testWidgets('a slow reading is waited for, and dropped once closed', (
      tester,
    ) async {
      final gate = port.gate = Completer<void>();
      final c = container();
      final subscription = c.listen(gameUsageProvider, (_, _) {});
      await second(tester);
      await second(tester);
      expect(port.reads, 1);
      expect(subscription.read(), isNull);

      subscription.close();
      await tester.pump(const Duration(milliseconds: 1));
      gate.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a reading of the previous game is not shown', (tester) async {
      final gate = port.gate = Completer<void>();
      final c = container();
      final subscription = c.listen(gameUsageProvider, (_, _) {});
      await tester.pump();
      expect(port.reads, 1);

      (c.read(perfMenuProvider.notifier) as _Perf).open(null);
      await tester.pump();
      gate.complete();
      await tester.pump();
      expect(subscription.read(), isNull);
      subscription.close();
      await tester.pump(const Duration(milliseconds: 1));
    });

    testWidgets('nothing without any figure', (tester) async {
      spend(Duration.zero, memory: null);
      final c = container();
      final subscription = c.listen(gameUsageProvider, (_, _) {});
      await tester.pump();
      expect(subscription.read(), isNull);
      await second(tester);
      expect(subscription.read(), const GameUsage(cpuPercent: 0));
      port.next = null;
      await second(tester);
      expect(subscription.read(), isNull);
      subscription.close();
      // The provider is released on the next turn, and its timer with it.
      await tester.pump(const Duration(milliseconds: 1));
    });

    testWidgets('nothing from the home', (tester) async {
      final c = container();
      (c.read(perfMenuProvider.notifier) as _Perf).open(null);
      final subscription = c.listen(gameUsageProvider, (_, _) {});
      await second(tester);
      expect(subscription.read(), isNull);
      expect(port.reads, 0);
    });

    testWidgets('shown in the menu, sampled only while it is open', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = ProviderContainer(
        overrides: [
          assetsRootProvider.overrideWithValue('/unused'),
          usagePortProvider.overrideWithValue(port),
          runningScopeProvider.overrideWithValue((_) => running),
          clockProvider.overrideWithValue(() => now),
          perfMenuProvider.overrideWith(_Perf.new),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: LauncherScopeHost(child: QuickMenu())),
        ),
      );
      expect(port.reads, 0);

      c.read(machineReadingsProvider.notifier).markRead({
        MachineReading.levels,
      });
      c
          .read(modalProvider.notifier)
          .show(const QuickMenuState(tab: QuickMenuTab.performance));
      await tester.pumpAndSettle();
      expect(find.textContaining('Memory 2.0 GB'), findsOneWidget);

      spend(const Duration(seconds: 2), memory: 640 * 1024 * 1024);
      final rebuilt = <Type>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add(element.widget.runtimeType);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await second(tester);
      debugOnRebuildDirtyWidget = null;
      expect(find.text('CPU 50 % of total · Memory 640 MB'), findsOneWidget);
      expect(rebuilt, contains(QuickGameUsage));
      expect(rebuilt, isNot(contains(QuickMenu)));

      c.read(modalProvider.notifier).hide();
      await tester.pumpAndSettle();
      final reads = port.reads;
      await tester.pump(const Duration(seconds: 5));
      expect(port.reads, reads);
    });
  });

  test('memory reads in the language of the player', () {
    expect(quickMemory(4509715661, const AppStrings('fr')), '4,2 Go');
    expect(quickMemory(4509715661, const AppStrings('en')), '4.2 GB');
    expect(quickMemory(5 * 1024 * 1024, const AppStrings('fr')), '5 Mo');
  });
}
