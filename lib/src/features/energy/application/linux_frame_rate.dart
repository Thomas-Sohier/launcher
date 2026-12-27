// Frames per second under gamescope: it writes `fps=59.9` every 300 frames in
// the pipe of `--stats-path`, which its session exports as `$GAMESCOPE_STATS`.
//
// The pipe is read by a `cat` of our own: opening a FIFO blocks until the other
// end is there, and only a process can be stopped at that point.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:switch_launcher/src/features/energy/application/frame_rate_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// A command being read: its output, and how to stop it.
typedef StreamedCommand = ({Stream<List<int>> output, void Function() stop});

typedef CommandStreamer =
    Future<StreamedCommand> Function(String executable, List<String> arguments);

Future<StreamedCommand> streamCommand(
  String executable,
  List<String> arguments,
) async {
  final process = await Process.start(executable, arguments);
  unawaited(process.stderr.drain<void>());
  return (output: process.stdout, stop: process.kill);
}

class LinuxFrameRate implements FrameRatePort {
  const LinuxFrameRate({required this.path, this.stream = streamCommand});

  /// The pipe of gamescope; null when the session has none.
  final String? path;
  final CommandStreamer stream;

  static final _line = RegExp(r'^fps=(\d+(?:\.\d+)?)$');

  @override
  bool get isSupported => path != null;

  @override
  Stream<double> watch() {
    final path = this.path;
    if (path == null) return const UnsupportedFrameRate().watch();
    StreamedCommand? command;
    StreamSubscription<String>? lines;
    var cancelled = false;
    late final StreamController<double> figures;

    void fail(Object error) {
      Log.perf.warning('frame rate unreadable', error);
      if (cancelled) return;
      figures.addError(FrameRateException('$error'));
      unawaited(figures.close());
    }

    Future<void> start() async {
      try {
        final started = await stream('cat', ['--', path]);
        if (cancelled) return started.stop();
        command = started;
        lines = started.output
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .listen(
              (line) {
                final fps = double.tryParse(
                  _line.firstMatch(line.trim())?[1] ?? '',
                );
                if (fps != null) figures.add(fps);
              },
              onError: fail,
              onDone: () => fail('the pipe of gamescope closed'),
            );
      } on ProcessException catch (e) {
        fail(e.message);
      }
    }

    figures = StreamController<double>(
      onListen: () => unawaited(start()),
      onCancel: () async {
        cancelled = true;
        command?.stop();
        await lines?.cancel();
      },
    );
    return figures.stream;
  }
}
