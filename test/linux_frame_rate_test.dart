import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/energy/application/frame_rate_port.dart';
import 'package:switch_launcher/src/features/energy/application/linux_frame_rate.dart';

void main() {
  (LinuxFrameRate, StreamController<List<int>>, List<String>) setUpPipe() {
    final output = StreamController<List<int>>();
    addTearDown(output.close);
    final calls = <String>[];
    final port = LinuxFrameRate(
      path: '/run/user/1000/gamescope.x/stats.pipe',
      stream: (executable, arguments) async {
        calls.add([executable, ...arguments].join(' '));
        return (output: output.stream, stop: () => calls.add('stop'));
      },
    );
    return (port, output, calls);
  }

  test('reads the figures of gamescope, whatever else it writes', () async {
    final (port, output, calls) = setUpPipe();
    final figures = <double>[];
    final sub = port.watch().listen(figures.add);
    await pumpEventQueue();
    for (final part in [
      'fps=59.9',
      '12000\nfocus=steam\nfps=nan\n',
      'focus=480\nfps=40.000000\nfps=',
    ]) {
      output.add(utf8.encode(part));
    }
    await pumpEventQueue();
    expect(figures, [59.912, 40]);
    expect(calls, ['cat -- /run/user/1000/gamescope.x/stats.pipe']);
    await sub.cancel();
    expect(calls.last, 'stop');
  });

  test('a closed pipe is an error of the contract', () async {
    final (port, output, _) = setUpPipe();
    final expected = expectLater(
      port.watch(),
      emitsInOrder([emitsError(isA<FrameRateException>()), emitsDone]),
    );
    await pumpEventQueue();
    await output.close();
    await expected;
  });

  test('a command that cannot start too', () async {
    final port = LinuxFrameRate(
      path: '/x',
      stream: (executable, arguments) =>
          throw ProcessException(executable, arguments, 'missing'),
    );
    await expectLater(port.watch(), emitsError(isA<FrameRateException>()));
  });

  test('no pipe, no figures', () async {
    const port = LinuxFrameRate(path: null);
    expect(port.isSupported, isFalse);
    await expectLater(port.watch(), emitsError(isA<FrameRateException>()));
  });
}
