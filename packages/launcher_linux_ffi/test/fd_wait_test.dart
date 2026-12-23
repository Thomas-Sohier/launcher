import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:launcher_linux_ffi/evdev.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';
import 'package:launcher_linux_ffi/process_exit.dart';
import 'package:test/test.dart';

void main() {
  test('off Linux, waiting is unsupported and exits are unknown', () async {
    expect(WakeSignal.new, throwsUnsupportedError);
    expect(DirectoryWatch.new, throwsUnsupportedError);
    expect(await ProcessExits().of(1), isFalse);
  }, skip: Platform.isLinux ? 'Unsupported-platform contract' : false);

  group('on Linux', () {
    test('a signal is seen once, then the wait times out', () {
      final poller = FdPoller();
      final wake = WakeSignal();
      addTearDown(() {
        poller.dispose();
        wake.close();
      });
      expect(poller.wait([wake.fd], timeout: Duration.zero).readable, isEmpty);
      wake
        ..signal()
        ..signal();
      expect(poller.wait([wake.fd]).readable, {wake.fd});
      expect(WakeSignal.attach(wake.fd).drain(), 2);
      expect(WakeSignal.attach(wake.fd).drain(), 0);
      expect(poller.wait([wake.fd], timeout: Duration.zero).readable, isEmpty);
    });

    test('the poller has a bounded lifecycle and rejects bad calls', () {
      final poller = FdPoller();
      expect(() => poller.wait([]), throwsArgumentError);
      expect(() => poller.wait([0], timeout: const Duration(milliseconds: -1)),
          throwsArgumentError);
      poller
        ..dispose()
        ..dispose();
      expect(() => poller.wait([0]), throwsStateError);
    });

    test('a signal wakes an isolate that sleeps without timeout', () async {
      final wake = WakeSignal();
      final fd = wake.fd;
      final woken = Isolate.run(() => FdPoller().wait([fd]).readable);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      wake.signal();
      expect(await woken.timeout(const Duration(seconds: 2)), {fd});
      wake.close();
    });

    test('a directory watch reports new, changed and removed entries', () {
      final dir = Directory.systemTemp.createTempSync('watch');
      final watch = DirectoryWatch();
      final poller = FdPoller();
      addTearDown(() {
        poller.dispose();
        watch
          ..close()
          ..close();
        dir.deleteSync(recursive: true);
      });
      bool changed() {
        final ready = poller.wait([watch.fd], timeout: Duration.zero);
        watch.drain();
        return ready.readable.isNotEmpty;
      }

      expect(watch.add('${dir.path}/missing'), isFalse);
      expect(watch.add(dir.path), isTrue);
      expect(watch.add(dir.path), isTrue);
      expect(changed(), isFalse);
      final file = File('${dir.path}/event0')..createSync();
      expect(changed(), isTrue);
      expect(changed(), isFalse);
      Process.runSync('chmod', ['600', file.path]);
      expect(changed(), isTrue);
      file.deleteSync();
      expect(changed(), isTrue);
    });

    test('the exit of a process is reported, dispose ends the other waits',
        () async {
      final exits = ProcessExits();
      final short = await Process.start('sleep', ['0.2']);
      final long = await Process.start('sleep', ['60']);
      addTearDown(long.kill);
      final waiting = Stopwatch()..start();
      final pending = exits.of(long.pid);
      expect(await exits.of(short.pid), isTrue);
      expect(waiting.elapsedMilliseconds, inInclusiveRange(50, 2000));

      await short.exitCode;
      expect(await exits.of(short.pid), isTrue, reason: 'already gone');

      await exits.dispose().timeout(const Duration(seconds: 2));
      expect(await pending, isFalse);
      expect(await exits.of(long.pid), isFalse);
    });

    test('a key filter is accepted by the kernel', () {
      final node = Directory('/dev/input')
          .listSync()
          .map((e) => e.path)
          .where((path) => path.contains('/event'))
          .firstOrNull;
      if (node == null) return markTestSkipped('no evdev node');
      final EvdevDevice device;
      try {
        device = EvdevDevice.open(node);
      } on FileSystemException {
        return markTestSkipped('evdev nodes are not readable');
      }
      addTearDown(device.close);
      expect(device.listenOnlyToKeys([114, 115]), isTrue);
      expect(() => device.listenOnlyToKeys([5000]), throwsRangeError);
    });
  }, skip: Platform.isLinux ? false : 'Requires Linux');
}
