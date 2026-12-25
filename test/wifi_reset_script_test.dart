// deploy/bazzite/switch-launcher-wifi-reset on a fake PCI bus.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/network/application/linux_wifi_recovery.dart';

import 'support/fake_bundle.dart';

void main() {
  group(
    'switch-launcher-wifi-reset',
    skip: Platform.isLinux ? false : 'Linux-only shell script',
    () {
      late Directory pci;
      setUp(() async {
        pci = await Directory.systemTemp.createTemp('wifi_reset_test_');
        File(p.join(pci.path, 'drivers_probe')).createSync();
      });
      tearDown(() async => pci.delete(recursive: true));

      File inBus(String path) => File(p.join(pci.path, path));

      void card(String address, String pciClass, {String? driver}) {
        inBus('devices/$address/class')
          ..createSync(recursive: true)
          ..writeAsStringSync('$pciClass\n');
        if (driver == null) return;
        for (final file in ['bind', 'unbind']) {
          inBus('drivers/$driver/$file').createSync(recursive: true);
        }
        Link(
          p.join(pci.path, 'devices', address, 'driver'),
        ).createSync(p.join(pci.path, 'drivers', driver));
      }

      Future<int> reset() async => (await Process.run('sh', [
        'deploy/bazzite/switch-launcher-wifi-reset',
        pci.path,
      ])).exitCode;

      test('reloads the driver of the Wi-Fi card alone', () async {
        card('0000:01:00.0', '0x028000', driver: 'mt7921e');
        card('0000:02:00.0', '0x020000', driver: 'r8169');
        card('0000:c2:00.0', '0x030000', driver: 'amdgpu');
        expect(await reset(), 0);
        for (final file in ['unbind', 'bind']) {
          expect(
            inBus('drivers/mt7921e/$file').readAsStringSync(),
            '0000:01:00.0\n',
          );
          expect(inBus('drivers/r8169/$file').readAsStringSync(), isEmpty);
          expect(inBus('drivers/amdgpu/$file').readAsStringSync(), isEmpty);
        }
      });

      test('a card left without a driver gets one again', () async {
        card('0000:01:00.0', '0x028000');
        expect(await reset(), 0);
        expect(inBus('drivers_probe').readAsStringSync(), '0000:01:00.0\n');
      });

      test('says so when there is no card', () async {
        card('0000:c2:00.0', '0x030000', driver: 'amdgpu');
        expect(await reset(), 1);
      });
    },
  );

  test('the launcher, the rule and the installer name the same unit', () {
    expect(
      repoFile('deploy/polkit/50-switch-launcher-wifi.rules'),
      contains('action.lookup("unit") == "$kWifiResetUnit"'),
    );
    expect(
      repoFile('deploy/bundle/install.sh'),
      contains('/etc/systemd/system/$kWifiResetUnit'),
    );
  });
}
