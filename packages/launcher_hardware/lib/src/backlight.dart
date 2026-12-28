// Rétroéclairage Linux : lecture dans sysfs, écriture par logind (sans root).

import 'dart:io';

import 'package:path/path.dart' as p;

/// logind `Session.SetBrightness` (bus système).
abstract interface class LogindBrightnessSink {
  Future<void> set(String subsystem, String device, int value);

  Future<void> close();
}

/// Un rétroéclairage `/sys/class/backlight/<name>`.
class Backlight {
  const Backlight(this.name, this.current, this.max);
  final String name;
  final int current;
  final int max;
}

abstract interface class BacklightReader {
  Future<Backlight?> read();
}

class SysfsBacklightReader implements BacklightReader {
  SysfsBacklightReader({this.root = '/sys/class/backlight'});
  final String root;

  @override
  Future<Backlight?> read() async {
    try {
      final dir = Directory(root);
      if (!await dir.exists()) return null;
      await for (final entry in dir.list()) {
        final name = entry.path.split(RegExp(r'[\\/]')).last;
        final max = int.tryParse(
          (await File(
            p.join(entry.path, 'max_brightness'),
          ).readAsString()).trim(),
        );
        final cur = int.tryParse(
          (await File(p.join(entry.path, 'brightness')).readAsString()).trim(),
        );
        if (max != null && max > 0 && cur != null) {
          return Backlight(name, cur, max);
        }
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }
}
