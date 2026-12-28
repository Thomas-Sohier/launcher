import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

class _Runner {
  final calls = <List<String>>[];
  final outputs = <String, ProcessResult>{};
  ProcessException? throwing;
  int exitCode = 0;

  Future<ProcessResult> call(String exe, List<String> args) async {
    final argv = [exe, ...args];
    calls.add(argv);
    if (throwing != null) throw throwing!;
    return outputs[argv.join(' ')] ?? ProcessResult(0, exitCode, '', 'denied');
  }
}

class _FakePort implements ConnectivityPort {
  _FakePort() {
    addTearDown(closeSinks);
  }

  /// Closes what this fake created.
  Future<void> closeSinks() => changes.close();

  ConnectivityStatus status = const ConnectivityStatus(
    wifi: true,
    bluetooth: true,
  );
  final calls = <String>[];
  bool fail = false;

  @override
  Future<ConnectivityStatus> read() async => status;

  final changes = StreamController<ConnectivityStatus>.broadcast();

  @override
  Stream<ConnectivityStatus> watch() => changes.stream;

  void _apply(String name, bool on, RadioKind radio) {
    if (fail) throw ConnectivityException(radio, 'Wi-Fi could not be switched');
    calls.add('$name:$on');
  }

  @override
  Future<void> setWifi({required bool on}) async {
    _apply('wifi', on, RadioKind.wifi);
    status = status.copyWith(wifi: on);
  }

  @override
  Future<void> setBluetooth({required bool on}) async {
    _apply('bt', on, RadioKind.bluetooth);
    status = status.copyWith(bluetooth: on);
  }

  @override
  Future<void> setAirplaneMode({required bool on}) async {
    _apply('air', on, RadioKind.airplane);
    status = ConnectivityStatus(wifi: !on, bluetooth: !on);
  }
}

void main() {
  group('LinuxConnectivity argv', () {
    test(
      'Wi-Fi goes through nmcli, Bluetooth and airplane through rfkill',
      () async {
        final runner = _Runner();
        final port = LinuxConnectivity(runner: runner.call);
        await port.setWifi(on: false);
        await port.setWifi(on: true);
        await port.setBluetooth(on: false);
        await port.setBluetooth(on: true);
        await port.setAirplaneMode(on: true);
        await port.setAirplaneMode(on: false);
        expect(runner.calls, [
          ['nmcli', 'radio', 'wifi', 'off'],
          ['nmcli', 'radio', 'wifi', 'on'],
          ['rfkill', 'block', 'bluetooth'],
          ['rfkill', 'unblock', 'bluetooth'],
          ['rfkill', 'block', 'all'],
          ['rfkill', 'unblock', 'all'],
        ]);
      },
    );

    test('a refusal or a missing binary becomes a typed exception', () async {
      final runner = _Runner()..exitCode = 1;
      final port = LinuxConnectivity(runner: runner.call);
      await expectLater(
        port.setWifi(on: true),
        throwsA(
          isA<ConnectivityException>()
              .having((e) => e.radio, 'radio', RadioKind.wifi)
              .having((e) => e.message, 'message', isNot(contains('denied'))),
        ),
      );
      runner.throwing = const ProcessException('rfkill', []);
      await expectLater(
        port.setBluetooth(on: true),
        throwsA(isA<ConnectivityException>()),
      );
      await expectLater(
        port.setAirplaneMode(on: true),
        throwsA(
          isA<ConnectivityException>().having(
            (e) => e.radio,
            'radio',
            RadioKind.airplane,
          ),
        ),
      );
    });

    test('fails cleanly without spawning when probe reports missing', () async {
      final runner = _Runner();
      final port = LinuxConnectivity(
        runner: runner.call,
        probe: ProgramProbe(
          environment: const {'PATH': '/usr/bin'},
          exists: (_) async => false,
        ),
      );
      await expectLater(
        port.setWifi(on: true),
        throwsA(isA<ConnectivityException>()),
      );
      await expectLater(
        port.setBluetooth(on: false),
        throwsA(isA<ConnectivityException>()),
      );
      expect(runner.calls, isEmpty);
    });

    test('translated messages exist in French', () {
      const fr = AppStrings('fr');
      for (final key in [
        'Wi-Fi could not be switched',
        'Bluetooth could not be switched',
        'Airplane mode could not be switched',
        UnsupportedConnectivity.reason,
      ]) {
        expect(fr.text(key), isNot(key));
      }
    });

    group('reading', () {
      late Directory root;

      void radio(String id, String type, {int soft = 0, int hard = 0}) {
        final dir = Directory('${root.path}/sys/class/rfkill/$id')
          ..createSync(recursive: true);
        File('${dir.path}/type').writeAsStringSync('$type\n');
        File('${dir.path}/soft').writeAsStringSync('$soft\n');
        File('${dir.path}/hard').writeAsStringSync('$hard\n');
      }

      setUp(() => root = Directory.systemTemp.createTempSync('rfkill'));
      tearDown(() => root.deleteSync(recursive: true));

      test('reads the radios without running a command', () async {
        final runner = _Runner();
        final port = LinuxConnectivity(runner: runner.call, root: root.path);
        radio('rfkill0', 'bluetooth');
        radio('rfkill1', 'wlan');
        radio('rfkill2', 'nfc', soft: 1);
        final status = await port.read();
        expect(status, const ConnectivityStatus(wifi: true, bluetooth: true));
        expect(status.airplane, isFalse);

        radio('rfkill0', 'bluetooth', soft: 1);
        radio('rfkill1', 'wlan', hard: 1);
        final off = await port.read();
        expect(off, const ConnectivityStatus(wifi: false, bluetooth: false));
        expect(off.airplane, isTrue);
        expect(runner.calls, isEmpty);
      });

      test('one blocked switch out of two turns the radio off', () async {
        radio('rfkill0', 'wlan', soft: 1);
        radio('rfkill1', 'wlan');
        expect(
          await LinuxConnectivity(root: root.path).read(),
          const ConnectivityStatus(wifi: false),
        );
      });

      test('no radio is null, never an exception', () async {
        final status = await LinuxConnectivity(root: root.path).read();
        expect(status, ConnectivityStatus.unavailable);
        expect(status.airplane, isNull);
      });

      test('a change announced by the kernel is read again', () async {
        final changes = StreamController<void>();
        addTearDown(changes.close);
        radio('rfkill0', 'wlan');
        final seen = StreamIterator(
          LinuxConnectivity(
            root: root.path,
            changes: () => changes.stream,
          ).watch(),
        );
        await seen.moveNext();
        expect(seen.current.wifi, isTrue);
        radio('rfkill0', 'wlan', soft: 1);
        changes.add(null);
        await seen.moveNext();
        expect(seen.current.wifi, isFalse);
        await seen.cancel();
      });
    });
  });

  test('the unsupported backend fails cleanly', () async {
    const port = UnsupportedConnectivity();
    expect(await port.read(), ConnectivityStatus.unavailable);
    await expectLater(
      port.setWifi(on: true),
      throwsA(isA<ConnectivityException>()),
    );
  });

  group('quick menu', () {
    Future<(ProviderContainer, _FakePort, ShellController)> open({
      _FakePort? port,
    }) async {
      final input = ManualInputService();
      await input.start([]);
      final fake = port ?? _FakePort();
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          compositorWarningProvider.overrideWithValue(null),
          connectivityPortProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await input.dispose();
      });
      final shell = container.read(shellControllerProvider.notifier);
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      return (container, fake, shell);
    }

    test('radios share a line: left/right move, A flips', () async {
      final (c, port, shell) = await open();
      expect(c.read(connectivityProvider).wifi, isTrue);
      // Brightness, volume and audio output are unavailable, so the menu opens
      // directly on the radio tiles.
      expect(c.read(quickMenuProvider), QuickRow.wifi);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(port.calls, ['wifi:false']);
      expect(c.read(connectivityProvider).wifi, isFalse);
      shell.navigate(NavKey.right);
      await pumpEventQueue();
      expect(c.read(quickMenuProvider), QuickRow.bluetooth);
      expect(port.calls, ['wifi:false']);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(port.calls.last, 'bt:false');
      shell.navigate(NavKey.right);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(c.read(quickMenuProvider), QuickRow.airplane);
      // Both radios are already off: A leaves airplane mode.
      expect(port.calls.last, 'air:false');
    });

    test('a radio switched elsewhere shows while the menu is up', () async {
      final (c, port, _) = await open();
      final menu = c.listen(connectivityFollowerProvider, (_, _) {});
      port.changes.add(const ConnectivityStatus(wifi: false, bluetooth: true));
      await pumpEventQueue();
      expect(c.read(connectivityProvider).wifi, isFalse);
      menu.close();
      await pumpEventQueue();
      expect(port.changes.hasListener, isFalse);
    });

    test('a failure shows a translated toast and re-reads the state', () async {
      final port = _FakePort()..fail = true;
      final (c, _, shell) = await open(port: port);
      var row = c.read(quickMenuProvider)!;
      while (row != QuickRow.wifi) {
        shell.navigate(NavKey.down);
        row = c.read(quickMenuProvider)!;
      }
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(c.read(toastProvider), isNotNull);
      expect(c.read(connectivityProvider).wifi, isTrue);
    });

    test('with no radio the rows are greyed out and skipped', () {
      expect(const QuickMachine().enabled(QuickRow.wifi), isFalse);
    });
  });
}
