import 'dart:io';

import 'package:launcher_input_linux/src/input_hotplug.dart';
import 'package:test/test.dart';

void main() {
  test('the shortest wait wins, null being no limit', () {
    const a = Duration(milliseconds: 1);
    const b = Duration(milliseconds: 2);
    expect(shortestWait(null, null), isNull);
    expect(shortestWait(a, null), a);
    expect(shortestWait(null, b), b);
    expect(shortestWait(a, b), a);
    expect(shortestWait(b, a), a);
  });

  test('a change is read once it settled, then nothing is due', () async {
    final hotplug = InputHotplug();
    addTearDown(hotplug.close);
    if (hotplug.fd == null) return markTestSkipped('no /dev/input here');
    expect(hotplug.untilDue, isNull, reason: 'nothing to do: sleep');
    hotplug.changed();
    expect(hotplug.isDue, isFalse);
    expect(hotplug.untilDue, greaterThan(Duration.zero));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(hotplug.isDue, isTrue);
    hotplug.rearm();
    expect(hotplug.untilDue, isNull);
  }, skip: Platform.isLinux ? false : 'Requires Linux');
}
