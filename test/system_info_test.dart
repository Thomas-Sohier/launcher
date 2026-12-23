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

/// `df -P -k /`: POSIX header, then one line per filesystem in 1024-byte
/// blocks (the kiosk's root filesystem, and a second line that must be
/// ignored).
const _dfOutput =
    'Filesystem     1024-blocks      Used Available Capacity Mounted on\n'
    '/dev/sda2        491238000 186721000 304517000      39% /\n'
    '/dev/sdb1        100000000  90000000  10000000      90% /media/usb\n';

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
    'takes the free space from df, in bytes, on the first filesystem',
    () async {
      tree.distribution();
      final info = await read();
      expect(info.diskFreeBytes, 304517000 * 1024);
      expect(info.diskTotalBytes, 491238000 * 1024);
    },
  );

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
