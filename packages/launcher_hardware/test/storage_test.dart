import 'dart:io';

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

ProgramProbe _probeWith(Set<String> available) => ProgramProbe(
  environment: const {'PATH': '/usr/bin'},
  pathListSeparator: ':',
  exists: (path) async => available.any((bin) => path == '/usr/bin/$bin'),
);

void main() {
  test('UnsupportedStorage returns empty list and refuses eject', () async {
    const storage = UnsupportedStorage();
    expect(await storage.listVolumes(), isEmpty);
    const vol = StorageVolume(
      id: '/dev/sda1@/run/media/user/USB',
      device: '/dev/sda1',
      mountPoint: '/run/media/user/USB',
      label: 'USB',
      kind: StorageVolumeKind.usb,
      totalBytes: 1000,
      freeBytes: 500,
      removable: true,
    );
    await expectLater(storage.eject(vol), throwsA(isA<StorageException>()));
    await storage.dispose();
  });

  test(
    'lists real volumes, filters pseudo-fs, deduplicates, and classifies',
    () async {
      final fs = MemorySysfsFs(
        files: {
          '/proc/mounts': '''
tmpfs /run tmpfs rw 0 0
/dev/nvme0n1p2 / btrfs rw 0 0
/dev/nvme0n1p2 /var btrfs rw 0 0
/dev/mmcblk0p1 /run/media/bazzite/SDCARD ext4 rw 0 0
/dev/sda1 /run/media/bazzite/My\\040USB vfat rw 0 0
/dev/sdb1 /boot/efi vfat rw 0 0
squashfs /snap/core squashfs ro 0 0
''',
          '/sys/block/nvme0n1/removable': '0\n',
          '/sys/block/mmcblk0/removable': '1\n',
          '/sys/block/sda/removable': '1\n',
        },
      );

      List<String>? lastCmd;
      final storage = LinuxStorage(
        fs: fs,
        probe: _probeWith({'df', 'udisksctl'}),
        runner: (exe, args) async {
          lastCmd = [exe, ...args];
          return ProcessResult(0, 0, '''
Filesystem 1B-blocks Used Available Capacity Mounted on
/dev/nvme0n1p2 1000000 400000 600000 40% /
/dev/mmcblk0p1 500000 100000 400000 20% /run/media/bazzite/SDCARD
/dev/sda1 200000 50000 150000 25% /run/media/bazzite/My USB
''', '');
        },
      );

      final volumes = await storage.listVolumes();
      expect(lastCmd, [
        'df',
        '-B1',
        '-P',
        '/',
        '/run/media/bazzite/My USB',
        '/run/media/bazzite/SDCARD',
      ]);
      expect(volumes, hasLength(3));

      expect(volumes[0].mountPoint, '/');
      expect(volumes[0].label, 'Internal');
      expect(volumes[0].kind, StorageVolumeKind.internal);
      expect(volumes[0].removable, isFalse);
      expect(volumes[0].totalBytes, 1000000);
      expect(volumes[0].freeBytes, 600000);

      expect(volumes[1].mountPoint, '/run/media/bazzite/My USB');
      expect(volumes[1].label, 'My USB');
      expect(volumes[1].kind, StorageVolumeKind.usb);
      expect(volumes[1].removable, isTrue);
      expect(volumes[1].totalBytes, 200000);
      expect(volumes[1].freeBytes, 150000);

      expect(volumes[2].mountPoint, '/run/media/bazzite/SDCARD');
      expect(volumes[2].label, 'SDCARD');
      expect(volumes[2].kind, StorageVolumeKind.sdCard);
      expect(volumes[2].removable, isTrue);
      expect(volumes[2].totalBytes, 500000);
      expect(volumes[2].freeBytes, 400000);
    },
  );

  test('degrades cleanly when df fails', () async {
    final fs = MemorySysfsFs(
      files: {
        '/proc/mounts': '/dev/nvme0n1p2 / ext4 rw 0 0\n',
        '/sys/block/nvme0n1/removable': '0\n',
      },
    );
    final storage = LinuxStorage(
      fs: fs,
      probe: _probeWith({'df'}),
      runner: (exe, args) async => ProcessResult(0, 1, '', 'df failed'),
    );
    final volumes = await storage.listVolumes();
    expect(volumes, hasLength(1));
    expect(volumes.single.totalBytes, 0);
    expect(volumes.single.freeBytes, 0);
  });

  test(
    'eject validates removability, udisksctl presence, and exit code',
    () async {
      const internal = StorageVolume(
        id: '/dev/nvme0n1p2@/',
        device: '/dev/nvme0n1p2',
        mountPoint: '/',
        label: 'Internal',
        kind: StorageVolumeKind.internal,
        totalBytes: 1000,
        freeBytes: 500,
        removable: false,
      );
      const usb = StorageVolume(
        id: '/dev/sda1@/run/media/bazzite/USB',
        device: '/dev/sda1',
        mountPoint: '/run/media/bazzite/USB',
        label: 'USB',
        kind: StorageVolumeKind.usb,
        totalBytes: 1000,
        freeBytes: 500,
        removable: true,
      );

      final noUdisks = LinuxStorage(
        fs: MemorySysfsFs(),
        probe: _probeWith(const {}),
        runner: (exe, args) async => ProcessResult(0, 0, '', ''),
      );
      await expectLater(
        noUdisks.eject(internal),
        throwsA(isA<StorageException>()),
      );
      await expectLater(noUdisks.eject(usb), throwsA(isA<StorageException>()));

      final commands = <List<String>>[];
      final ok = LinuxStorage(
        fs: MemorySysfsFs(),
        probe: _probeWith({'udisksctl'}),
        runner: (exe, args) async {
          commands.add([exe, ...args]);
          return ProcessResult(0, 0, '', '');
        },
      );
      await ok.eject(usb);
      expect(commands, [
        ['udisksctl', 'unmount', '-b', '/dev/sda1'],
      ]);

      final failing = LinuxStorage(
        fs: MemorySysfsFs(),
        probe: _probeWith({'udisksctl'}),
        runner: (exe, args) async => ProcessResult(0, 1, '', 'device is busy'),
      );
      await expectLater(
        failing.eject(usb),
        throwsA(
          isA<StorageException>().having(
            (e) => e.message,
            'message',
            'device is busy',
          ),
        ),
      );
    },
  );

  test('StorageVolume equality compares all fields by value', () {
    const a = StorageVolume(
      id: 'id1',
      device: '/dev/sda1',
      mountPoint: '/mnt/usb',
      label: 'USB',
      kind: StorageVolumeKind.usb,
      totalBytes: 100,
      freeBytes: 50,
      removable: true,
    );
    const b = StorageVolume(
      id: 'id1',
      device: '/dev/sda1',
      mountPoint: '/mnt/usb',
      label: 'USB',
      kind: StorageVolumeKind.usb,
      totalBytes: 100,
      freeBytes: 50,
      removable: true,
    );
    const c = StorageVolume(
      id: 'id2',
      device: '/dev/sdb1',
      mountPoint: '/mnt/sd',
      label: 'SD',
      kind: StorageVolumeKind.sdCard,
      totalBytes: 100,
      freeBytes: 50,
      removable: true,
    );
    expect(a, equals(b));
    expect(a.hashCode, equals(b.hashCode));
    expect(a, isNot(equals(c)));
  });
}
