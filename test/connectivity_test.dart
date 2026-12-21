import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/linux_connectivity.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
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
  var status = const ConnectivityStatus(wifi: true, bluetooth: true);
  final calls = <String>[];
  bool fail = false;

  @override
  Future<ConnectivityStatus> read() async => status;

  void _apply(String name, bool on, RadioKind radio) {
    if (fail) throw ConnectivityException(radio, 'Wi-Fi could not be switched');
    calls.add('$name:$on');
  }

  @override
  Future<void> setWifi(bool on) async {
    _apply('wifi', on, RadioKind.wifi);
    status = status.copyWith(wifi: on);
  }

  @override
  Future<void> setBluetooth(bool on) async {
    _apply('bt', on, RadioKind.bluetooth);
    status = status.copyWith(bluetooth: on);
  }

  @override
  Future<void> setAirplaneMode(bool on) async {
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
        await port.setWifi(false);
        await port.setWifi(true);
        await port.setBluetooth(false);
        await port.setBluetooth(true);
        await port.setAirplaneMode(true);
        await port.setAirplaneMode(false);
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
        port.setWifi(true),
        throwsA(
          isA<ConnectivityException>()
              .having((e) => e.radio, 'radio', RadioKind.wifi)
              .having((e) => e.message, 'message', isNot(contains('denied'))),
        ),
      );
      runner.throwing = const ProcessException('rfkill', []);
      await expectLater(
        port.setBluetooth(true),
        throwsA(isA<ConnectivityException>()),
      );
      await expectLater(
        port.setAirplaneMode(true),
        throwsA(
          isA<ConnectivityException>().having(
            (e) => e.radio,
            'radio',
            RadioKind.airplane,
          ),
        ),
      );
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

    ProcessResult out(String stdout) => ProcessResult(0, 0, stdout, '');

    test('reads the radios', () async {
      final runner = _Runner()
        ..outputs['nmcli radio wifi'] = out('enabled\n')
        ..outputs['rfkill list bluetooth'] = out(
          '0: hci0: Bluetooth\n\tSoft blocked: no\n\tHard blocked: no\n',
        );
      final status = await LinuxConnectivity(runner: runner.call).read();
      expect(status, const ConnectivityStatus(wifi: true, bluetooth: true));
      expect(status.airplane, isFalse);

      runner.outputs['nmcli radio wifi'] = out('disabled\n');
      runner.outputs['rfkill list bluetooth'] = out(
        '0: hci0: Bluetooth\n\tSoft blocked: yes\n\tHard blocked: no\n',
      );
      final off = await LinuxConnectivity(runner: runner.call).read();
      expect(off, const ConnectivityStatus(wifi: false, bluetooth: false));
      expect(off.airplane, isTrue);
    });

    test('unreadable radios are null, never an exception', () async {
      final runner = _Runner()..throwing = const ProcessException('nmcli', []);
      final status = await LinuxConnectivity(runner: runner.call).read();
      expect(status, ConnectivityStatus.unavailable);
      expect(status.airplane, isNull);
    });
  });

  test('the unsupported backend fails cleanly', () async {
    const port = UnsupportedConnectivity();
    expect(await port.read(), ConnectivityStatus.unavailable);
    await expectLater(
      port.setWifi(true),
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

    test('radios sit under the volume row, A flips, left/right set', () async {
      final (c, port, shell) = await open();
      expect(c.read(connectivityProvider).wifi, isTrue);
      shell.navigate(NavKey.down); // volume (Unsupported brightness is greyed)
      await pumpEventQueue();
      var row = c.read(quickMenuProvider)!;
      while (row != QuickRow.wifi) {
        shell.navigate(NavKey.down);
        row = c.read(quickMenuProvider)!;
      }
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(port.calls, ['wifi:false']);
      expect(c.read(connectivityProvider).wifi, isFalse);
      shell.navigate(NavKey.right);
      await pumpEventQueue();
      expect(port.calls, ['wifi:false', 'wifi:true']);
      shell.navigate(NavKey.down);
      shell.navigate(NavKey.left);
      await pumpEventQueue();
      expect(c.read(quickMenuProvider), QuickRow.bluetooth);
      expect(port.calls.last, 'bt:false');
      shell.navigate(NavKey.down);
      shell.navigate(NavKey.a);
      await pumpEventQueue();
      expect(c.read(quickMenuProvider), QuickRow.airplane);
      expect(port.calls.last, 'air:true');
      expect(c.read(connectivityProvider).airplane, isTrue);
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
      const none = ConnectivityStatus.unavailable;
      expect(
        rowEnabled(
          QuickRow.wifi,
          QuickSettings.unavailable,
          const PerfMenuState(),
          none,
        ),
        isFalse,
      );
    });
  });
}
