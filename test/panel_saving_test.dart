// Backlight saving of the built-in panel: where it is found, what is written,
// and when: on battery only, never before the player asks.

import 'dart:io' show FileSystemException, OSError;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/application/linux_panel_saving.dart';
import 'package:switch_launcher/src/features/battery/application/panel_saving_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/panel_saving_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

class _Panel implements PanelSavingPort {
  _Panel({this.supported = true, this.fails = false});

  final bool supported;
  bool fails;
  final levels = <int>[];

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<void> setLevel(int level) async {
    if (fails) {
      throw const PanelSavingException('Could not change the panel saving');
    }
    levels.add(level);
  }
}

class _Battery extends BatteryStatusNotifier {
  @override
  BatteryStatus? build() => null;

  void plug({required bool plugged}) => state = BatteryStatus(
    percent: 60,
    charge: plugged ? BatteryCharge.charging : BatteryCharge.discharging,
  );
}

class _Config extends Notifier<Settings> {
  @override
  Settings build() => const Settings();

  void level(int level) =>
      state = Settings(energy: EnergySettings(panelSavingLevel: level));
}

final _config = NotifierProvider<_Config, Settings>(_Config.new);

void main() {
  group('LinuxPanelSaving', () {
    const attribute = '/sys/class/drm/card1-eDP-1/amdgpu/panel_power_savings';

    (LinuxPanelSaving, Map<String, String>) panel({
      List<String> entries = const ['card1', 'card1-DP-1', 'card1-eDP-1'],
      bool writable = true,
      bool fails = false,
    }) {
      final written = <String, String>{};
      return (
        LinuxPanelSaving(
          listEntries: (_) async => entries,
          canWrite: (path) async => writable && path == attribute,
          writeFile: (path, value) async {
            if (fails) throw StateError('refused');
            written[path] = value;
          },
        ),
        written,
      );
    }

    test('writes the built-in panel only, within its bounds', () async {
      final (port, written) = panel();
      expect(await port.isSupported(), isTrue);
      await port.setLevel(2);
      expect(written, {attribute: '2'});
      await port.setLevel(9);
      expect(written, {attribute: '4'});
      await port.setLevel(-1);
      expect(written, {attribute: '0'});
    });

    test('no built-in panel, or not ours to write: unsupported', () async {
      for (final (port, _) in [
        panel(entries: const ['card1-DP-1', 'renderD128']),
        panel(writable: false),
      ]) {
        expect(await port.isSupported(), isFalse);
        await expectLater(
          port.setLevel(1),
          throwsA(isA<PanelSavingException>()),
        );
      }
    });

    test('held by the compositor of the desktop: says to restart', () async {
      final port = LinuxPanelSaving(
        listEntries: (_) async => const ['card1-eDP-1'],
        canWrite: (_) async => true,
        writeFile: (path, _) async =>
            throw FileSystemException('write', path, const OSError('busy', 16)),
      );
      await expectLater(
        port.setLevel(3),
        throwsA(
          isA<PanelSavingException>().having(
            (e) => e.message,
            'message',
            contains('restart the console'),
          ),
        ),
      );
    });

    test('a refusal comes back in the type of the contract', () async {
      final (port, _) = panel(fails: true);
      await expectLater(port.setLevel(1), throwsA(isA<PanelSavingException>()));
    });
  });

  group('panelSavingSyncProvider', () {
    (ProviderContainer, _Battery) open(PanelSavingPort port) {
      final container = ProviderContainer(
        overrides: [
          panelSavingPortProvider.overrideWithValue(port),
          batteryStatusProvider.overrideWith(_Battery.new),
          settingsProvider.overrideWith((ref) => ref.watch(_config)),
        ],
      );
      addTearDown(container.dispose);
      container
        ..listen(panelSavingSyncProvider, (_, _) {})
        ..listen(toastProvider, (_, _) {});
      return (
        container,
        container.read(batteryStatusProvider.notifier) as _Battery,
      );
    }

    test('nothing is written before the player chooses', () async {
      final panel = _Panel();
      final (_, battery) = open(panel);
      battery.plug(plugged: false);
      await pumpEventQueue();
      battery.plug(plugged: true);
      await pumpEventQueue();
      expect(panel.levels, isEmpty);
    });

    test('the level holds on battery and leaves on mains', () async {
      final panel = _Panel();
      final (container, battery) = open(panel);
      battery.plug(plugged: true);
      container.read(_config.notifier).level(2);
      await pumpEventQueue();
      battery.plug(plugged: false);
      await pumpEventQueue();
      battery.plug(plugged: true);
      await pumpEventQueue();
      battery.plug(plugged: false);
      await pumpEventQueue();
      container.read(_config.notifier).level(0);
      await pumpEventQueue();
      expect(panel.levels, [0, 2, 0, 2, 0]);
    });

    test(
      'a refusal is said once per change, unsupported stays silent',
      () async {
        final (container, battery) = open(_Panel(fails: true));
        container.read(_config.notifier).level(1);
        battery.plug(plugged: false);
        await pumpEventQueue();
        expect(
          container.read(toastProvider)?.message,
          contains('panel saving'),
        );

        final silent = _Panel(supported: false);
        final (other, unplugged) = open(silent);
        other.read(_config.notifier).level(1);
        unplugged.plug(plugged: false);
        await pumpEventQueue();
        expect(silent.levels, isEmpty);
        expect(other.read(toastProvider), isNull);
      },
    );
  });
}
