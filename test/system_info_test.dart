// The About page's reading of the machine: the kernel's files, and `df` for
// the free space — both from a fake tree and a fake runner.

import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/system/application/linux_system_info.dart';
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';

/// A fake `/` in a temp directory.
class _Tree {
  _Tree() : root = Directory.systemTemp.createTempSync('system_info_').path;

  final String root;

  void file(String path, String content) => (File(
    '$root$path',
  )..createSync(recursive: true)).writeAsStringSync(content);

  void delete() => Directory(root).deleteSync(recursive: true);

  void distribution({String prettyName = '"Debian GNU/Linux 12 (bookworm)"'}) =>
      file(
        '/etc/os-release',
        'PRETTY_NAME=$prettyName\nNAME="Debian GNU/Linux"\nID=debian\n',
      );
}

/// `df -P -k`: POSIX header, then one line per filesystem in 1024-byte
/// blocks (the kiosk's root filesystem, and a removable USB drive).
const _dfOutput =
    'Filesystem     1024-blocks      Used Available Capacity Mounted on\n'
    '/dev/sda2        491238000 186721000 304517000      39% /\n'
    '/dev/sdb1        100000000  90000000  10000000      90% /media/usb\n';

/// Realistic Bazzite / ostree + btrfs `df -P -k` output with duplicate root
/// subvolumes, pseudo-filesystems, boot partitions, and removable media.
const _bazziteDfOutput =
    'Filesystem     1024-blocks      Used Available Capacity Mounted on\n'
    'devtmpfs           8000000         0   8000000       0% /dev\n'
    'tmpfs              8100000     12345   8087655       1% /dev/shm\n'
    'tmpfs              3240000      2048   3237952       1% /run\n'
    '/dev/nvme0n1p3   975000000 400000000 575000000      42% /sysroot\n'
    '/dev/nvme0n1p3   975000000 400000000 575000000      42% /\n'
    '/dev/nvme0n1p3   975000000 400000000 575000000      42% /var\n'
    '/dev/nvme0n1p3   975000000 400000000 575000000      42% /var/home\n'
    '/dev/nvme0n1p2     1000000    300000    700000      30% /boot\n'
    '/dev/nvme0n1p1      500000     50000    450000      10% /boot/efi\n'
    'efivarfs               128        40        88      32% /sys/firmware/efi/efivars\n'
    'squashfs            120000    120000         0     100% /snap/core\n'
    '/dev/loop0          120000    120000         0     100% /var/lib/snapd/snap/core\n'
    'overlay          975000000 400000000 575000000      42% /var/lib/containers/storage/overlay\n'
    'proc                     0         0         0        - /proc\n'
    'sysfs                    0         0         0        - /sys\n'
    'cgroup2                  0         0         0        - /sys/fs/cgroup\n'
    'fuse.portal              0         0         0        - /run/user/1000/doc\n'
    'portal                   0         0         0        - /run/user/1000/gvfs\n'
    '/dev/mmcblk0p1   512000000 200000000 312000000      40% /run/media/bazzite/SDCard\n'
    '/dev/sda1        256000000 100000000 156000000      40% /run/media/bazzite/My Games\n'
    '/dev/sdb1        128000000  28000000 100000000      22% /mnt/Archive\n';

void main() {
  late _Tree tree;
  setUp(() => tree = _Tree());
  tearDown(() => tree.delete());

  Future<SystemInfo> read({
    Future<ProcessResult> Function(String, List<String>)? runner,
  }) => LinuxSystemInfo(
    root: tree.root,
    runner: runner ?? (_, _) async => ProcessResult(0, 0, _dfOutput, ''),
  ).read();

  test(
    'reads the host name, the distribution, the kernel and the uptime',
    () async {
      tree
        ..file('/proc/sys/kernel/hostname', 'switch-kiosk\n')
        ..file('/proc/sys/kernel/osrelease', '6.1.0-13-amd64\n')
        ..file('/proc/uptime', '277932.45 1182932.10\n')
        ..distribution();

      final info = await read();
      expect(info.machine, 'switch-kiosk');
      expect(info.operatingSystem, 'Debian GNU/Linux 12 (bookworm)');
      expect(info.kernel, '6.1.0-13-amd64');
      expect(info.uptime, const Duration(milliseconds: 277932450));
    },
  );

  test(
    'takes the free space from df -P -k and lists internal + removable volumes',
    () async {
      tree.distribution();
      String? invokedExe;
      List<String>? invokedArgs;
      final info = await read(
        runner: (exe, args) async {
          invokedExe = exe;
          invokedArgs = args;
          return ProcessResult(0, 0, _dfOutput, '');
        },
      );
      expect(invokedExe, 'df');
      expect(invokedArgs, ['-P', '-k']);
      expect(info.diskFreeBytes, 304517000 * 1024);
      expect(info.diskTotalBytes, 491238000 * 1024);
      expect(info.volumes, const [
        StorageVolume(
          label: 'Internal',
          freeBytes: 304517000 * 1024,
          totalBytes: 491238000 * 1024,
        ),
        StorageVolume(
          label: 'usb',
          freeBytes: 10000000 * 1024,
          totalBytes: 100000000 * 1024,
          isRemovable: true,
        ),
      ]);
    },
  );

  test(
    'deduplicates ostree/btrfs root mounts, skips pseudo-FS, and labels SD/USB volumes cleanly',
    () async {
      final info = await read(
        runner: (_, _) async => ProcessResult(0, 0, _bazziteDfOutput, ''),
      );

      expect(info.diskFreeBytes, 575000000 * 1024);
      expect(info.diskTotalBytes, 975000000 * 1024);
      expect(info.volumes, const [
        StorageVolume(
          label: 'Internal',
          freeBytes: 575000000 * 1024,
          totalBytes: 975000000 * 1024,
        ),
        StorageVolume(
          label: 'SDCard',
          freeBytes: 312000000 * 1024,
          totalBytes: 512000000 * 1024,
          isRemovable: true,
        ),
        StorageVolume(
          label: 'My Games',
          freeBytes: 156000000 * 1024,
          totalBytes: 256000000 * 1024,
          isRemovable: true,
        ),
        StorageVolume(
          label: 'Archive',
          freeBytes: 100000000 * 1024,
          totalBytes: 128000000 * 1024,
          isRemovable: true,
        ),
      ]);
      // No raw OS paths leak into StorageVolume labels.
      for (final volume in info.volumes) {
        expect(volume.label.contains('/'), isFalse);
      }
    },
  );

  test('falls back cleanly when df output does not contain /', () async {
    const noRootDf =
        'Filesystem     1024-blocks      Used Available Capacity Mounted on\n'
        'tmpfs              8100000     12345   8087655       1% /tmp\n'
        '/dev/mmcblk0p1   512000000 200000000 312000000      40% /run/media/SDCard\n';

    final info = await read(
      runner: (_, _) async => ProcessResult(0, 0, noRootDf, ''),
    );
    expect(info.diskFreeBytes, isNull);
    expect(info.diskTotalBytes, isNull);
    expect(info.volumes, const [
      StorageVolume(
        label: 'SDCard',
        freeBytes: 312000000 * 1024,
        totalBytes: 512000000 * 1024,
        isRemovable: true,
      ),
    ]);
  });

  test('StorageVolume and SystemInfo equality compare volumes by value', () {
    const v1 = StorageVolume(
      label: 'SDCard',
      freeBytes: 100,
      totalBytes: 200,
      isRemovable: true,
    );
    const v2 = StorageVolume(
      label: 'SDCard',
      freeBytes: 100,
      totalBytes: 200,
      isRemovable: true,
    );
    const v3 = StorageVolume(
      label: 'Internal',
      freeBytes: 100,
      totalBytes: 200,
    );

    expect(v1, v2);
    expect(v1.hashCode, v2.hashCode);
    expect(v1, isNot(v3));

    const s1 = SystemInfo(volumes: [v1]);
    const s2 = SystemInfo(volumes: [v2]);
    const s3 = SystemInfo(volumes: [v3]);

    expect(s1, s2);
    expect(s1.hashCode, s2.hashCode);
    expect(s1, isNot(s3));
  });

  test('a missing file or a failed df leaves the field empty', () async {
    // Nothing written at all: every file is absent.
    final missing = await LinuxSystemInfo(
      root: tree.root,
      runner: (_, _) async => throw const ProcessException('df', []),
    ).read();
    expect(missing, const SystemInfo());

    final refused = await LinuxSystemInfo(
      root: tree.root,
      runner: (_, _) async =>
          ProcessResult(0, 1, '', 'df: /: Permission denied'),
    ).read();
    expect(refused.diskFreeBytes, isNull);
    expect(refused.diskTotalBytes, isNull);
    expect(refused.volumes, isEmpty);
  });

  test('an unreadable os-release is not an error', () async {
    tree.distribution(prettyName: '""');
    expect((await read()).operatingSystem, isNull);
  });

  test('the fallback backend reports nothing rather than failing', () async {
    expect(await const UnsupportedSystemInfo().read(), const SystemInfo());
  });

  group('System information rows', () {
    Map<String, String> values(SettingsView view, {String language = 'fr'}) {
      final system = kSettingsSchema.firstWhere((cat) => cat.title == 'System');
      final version = system.rows.firstWhere((row) => row.label == 'Version');
      final info = system.rows.firstWhere(
        (row) => row.label == 'System information',
      );
      final strings = AppStrings(language);
      return {
        version.label: version.value!(view, const Settings(), strings),
        for (final row in info.subRows)
          row.label: row.value!(view, const Settings(), strings),
      };
    }

    test('report the machine, the display and the address', () {
      final rows = values(
        SettingsView(
          guideBinding: Binding.guideButton(),
          gamepadCount: 1,
          system: const SystemInfo(
            machine: 'switch-kiosk',
            operatingSystem: 'Debian GNU/Linux 12 (bookworm)',
            kernel: '6.1.0-13-amd64',
            uptime: Duration(days: 3, hours: 4, minutes: 12),
            diskFreeBytes: 312000000000,
            diskTotalBytes: 503400000000,
          ),
          address: '192.168.1.42',
          screenSize: const Size(1920, 1080),
        ),
      );
      expect(rows['Version'], kAppVersion);
      expect(rows['Machine'], 'switch-kiosk');
      expect(rows['Operating system'], 'Debian GNU/Linux 12 (bookworm)');
      expect(rows['Kernel'], '6.1.0-13-amd64');
      expect(rows['Uptime'], '3 j 4 h');
      expect(rows['Disk'], '312,0 Go libres sur 503');
      expect(rows['Display'], '1920 × 1080');
      expect(rows['IP address'], '192.168.1.42');
    });

    test('say "unknown" instead of staying blank', () {
      final rows = values(
        SettingsView(guideBinding: Binding.guideButton(), gamepadCount: 0),
      );
      for (final label in [
        'Machine',
        'Operating system',
        'Kernel',
        'Uptime',
        'Disk',
        'Display',
        'IP address',
      ]) {
        expect(rows[label], 'Inconnu', reason: label);
      }
    });
  });

  test('the provider asks the backend its platform selected', () async {
    expect(platformSystemInfo(), isA<SystemInfoPort>());
    if (Platform.isLinux) {
      expect(platformSystemInfo(), isA<LinuxSystemInfo>());
    }
  });
}
