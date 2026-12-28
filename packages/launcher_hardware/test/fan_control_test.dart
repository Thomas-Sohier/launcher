import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:test/test.dart';

void main() {
  test('UnsupportedFanControl reports no fans and rejects writes', () async {
    const port = UnsupportedFanControl();
    expect(await port.readFans(), isEmpty);
    expect(await port.isControllable(), isFalse);
    await expectLater(
      () => port.setTargetRpm(3500),
      throwsA(isA<FanControlException>()),
    );
    await port.setAuto();
    await port.dispose();
  });

  test(
    'LinuxFanControl discovers read-only and controllable hwmon fans',
    () async {
      final files = <String, String>{
        '/sys/class/hwmon/hwmon9/name': 'lenovo_wmi_other\n',
        '/sys/class/hwmon/hwmon9/fan1_input': '3374\n',
        '/sys/class/hwmon/hwmon9/fan1_target': '0\n',
        '/sys/class/hwmon/hwmon9/fan2_input': '0\n',
      };
      final port = LinuxFanControl(
        readFile: (path) async => files[path],
        writeFile: (path, value) async => files[path] = '$value\n',
        listDirs: (path) async => path == '/sys/class/hwmon'
            ? const ['/sys/class/hwmon/hwmon9']
            : const [],
        isWritable: (path) => path == '/sys/class/hwmon/hwmon9/fan1_target',
      );

      expect(await port.isControllable(), isTrue);
      final initial = await port.readFans();
      expect(initial, [
        const FanReading(
          id: 'lenovo_wmi_other:fan1',
          rpm: 3374,
          controllable: true,
        ),
        const FanReading(id: 'lenovo_wmi_other:fan2', rpm: 0),
      ]);

      await port.setTargetRpm(4200);
      expect(files['/sys/class/hwmon/hwmon9/fan1_target'], '4200\n');
      final manual = await port.readFans();
      expect(manual.first.mode, FanMode.manual);
      expect(manual.first.targetRpm, 4200);

      await port.setAuto();
      expect(files['/sys/class/hwmon/hwmon9/fan1_target'], '0\n');
      final restored = await port.readFans();
      expect(restored.first.mode, FanMode.auto);
      expect(restored.first.targetRpm, isNull);
    },
  );

  test(
    'LinuxFanControl throws when no controllable fan exists or RPM < 0',
    () async {
      final files = <String, String>{
        '/sys/class/hwmon/hwmon9/name': 'lenovo_wmi_other\n',
        '/sys/class/hwmon/hwmon9/fan1_input': '3100\n',
      };
      final port = LinuxFanControl(
        readFile: (path) async => files[path],
        writeFile: (_, _) async {},
        listDirs: (path) async => path == '/sys/class/hwmon'
            ? const ['/sys/class/hwmon/hwmon9']
            : const [],
        isWritable: (_) => false,
      );

      expect(await port.isControllable(), isFalse);
      await expectLater(
        () => port.setTargetRpm(3500),
        throwsA(isA<FanControlException>()),
      );
      await expectLater(
        () => port.setTargetRpm(-100),
        throwsA(isA<FanControlException>()),
      );
    },
  );
}
