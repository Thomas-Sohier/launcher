import 'dart:io';

import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

void main() {
  group('MemorySysfsFs', () {
    test(
      'reads, writes, checks existence, and lists direct children',
      () async {
        final fs = MemorySysfsFs(
          files: {
            '/sys/class/hwmon/hwmon0/name': 'amdgpu\n',
            '/sys/class/hwmon/hwmon0/fan1_input': '2400\n',
            '/sys/class/hwmon/hwmon1/name': 'lenovo_wmi_other\n',
          },
          dirs: {'/sys/class/hwmon/hwmon2'},
          readOnlyPaths: {'/sys/class/hwmon/hwmon0/fan1_input'},
        );

        expect(await fs.read('/sys/class/hwmon/hwmon0/name'), 'amdgpu\n');
        expect(await fs.read('/sys/class/hwmon/missing'), isNull);

        expect(await fs.exists('/sys/class/hwmon'), isTrue);
        expect(await fs.exists('/sys/class/hwmon/hwmon0'), isTrue);
        expect(await fs.exists('/sys/class/hwmon/hwmon2'), isTrue);
        expect(await fs.exists('/sys/class/hwmon/hwmon9'), isFalse);

        expect(await fs.listDirs('/sys/class/hwmon'), [
          '/sys/class/hwmon/hwmon0',
          '/sys/class/hwmon/hwmon1',
          '/sys/class/hwmon/hwmon2',
        ]);
        expect(await fs.listDirs('/sys/class/missing'), isEmpty);

        expect(
          await fs.isWritable('/sys/class/hwmon/hwmon0/fan1_input'),
          isFalse,
        );
        await expectLater(
          fs.write('/sys/class/hwmon/hwmon0/fan1_input', '3000'),
          throwsA(isA<FileSystemException>()),
        );

        expect(
          await fs.isWritable('/sys/class/hwmon/hwmon0/fan1_target'),
          isTrue,
        );
        await fs.write('/sys/class/hwmon/hwmon0/fan1_target', '3500');
        expect(await fs.read('/sys/class/hwmon/hwmon0/fan1_target'), '3500');
      },
    );
  });

  group('LinuxSysfsFs', () {
    test('performs async read/write/exists/isWritable/listDirs', () async {
      final root = await Directory.systemTemp.createTemp('sysfs_fs_test_');
      addTearDown(() => root.delete(recursive: true));

      const fs = LinuxSysfsFs();
      final subA = Directory('${root.path}/a');
      final subB = Directory('${root.path}/b');
      await subB.create();
      await subA.create();
      final filePath = '${subA.path}/value';

      expect(await fs.exists(filePath), isFalse);
      expect(await fs.read(filePath), isNull);
      expect(await fs.isWritable(filePath), isFalse);
      expect(await fs.exists(filePath), isFalse);

      await fs.write(filePath, '42\n');
      expect(await fs.exists(filePath), isTrue);
      expect(await fs.isWritable(filePath), isTrue);
      expect(await fs.exists(subA.path), isTrue);
      expect(await fs.read(filePath), '42\n');
      expect(await fs.listDirs(root.path), [subA.path, subB.path]);
      expect(await fs.listDirs('${root.path}/nope'), isEmpty);
    });
  });
}
