@TestOn("linux")
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';

/// Real processes: the kernel announces their end.
void main() {
  /// A group whose leader exits first, leaving `sleep` [seconds] behind.
  Future<int> group(String seconds) async {
    final leader = await Process.start('setsid', [
      'sh',
      '-c',
      'sleep $seconds & exit 0',
    ]);
    await leader.exitCode;
    return leader.pid;
  }

  // Far longer than the test: only the kernel can end the waits in time.
  LinuxProcess port() => LinuxProcess(
    environment: const {},
    pollInterval: const Duration(seconds: 30),
  );

  test('a group is followed until its last process, without polling', () async {
    final process = port();
    addTearDown(process.dispose);
    final scope = ProcessScope.group(await group('0.4'));
    expect(process.isAlive(scope), isTrue);
    final waiting = Stopwatch()..start();
    await process.exited(scope).timeout(const Duration(seconds: 5));
    expect(waiting.elapsedMilliseconds, greaterThan(100));
    expect(process.isAlive(scope), isFalse);
  });

  test('dispose never passes a running application for a closed one', () async {
    final process = port();
    final scope = ProcessScope.group(await group('30'));
    addTearDown(() => Process.run('kill', ['-9', '--', '-${scope.id}']));
    var ended = false;
    unawaited(process.exited(scope).then((_) => ended = true));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await process.dispose().timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ended, isFalse);
    expect(process.isAlive(scope), isTrue);
  });
}
