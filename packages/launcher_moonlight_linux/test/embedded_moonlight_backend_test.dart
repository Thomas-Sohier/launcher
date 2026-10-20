import 'dart:convert';
import 'dart:io';

import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:launcher_moonlight_linux/launcher_moonlight_linux.dart';
import 'package:test/test.dart';

/// Records the argv each collaborator receives and answers like the real
/// binaries/Sunshine would.
class _Recorder {
  final List<List<String>> calls = [];

  Future<ProcessResult> run(String executable, List<String> arguments) async {
    calls.add([executable, ...arguments]);
    final action = arguments.isEmpty ? '' : arguments.first;
    if (executable.contains('helper')) {
      if (action == 'artwork') {
        // The helper downloads into the file it is given, then reports it.
        final output = arguments[arguments.indexOf('--output') + 1];
        await File(output).writeAsBytes(_png);
        return ProcessResult(
          0,
          0,
          jsonEncode({'schema': moonlightHelperSchema, 'path': output}),
          '',
        );
      }
      final payload = switch (action) {
        'apps' => {
            'schema': moonlightHelperSchema,
            'applications': [
              {'id': 42, 'title': 'Desktop'},
            ],
          },
        'pair' => {'schema': moonlightHelperSchema, 'paired': true},
        _ => throw StateError('unexpected helper action $action'),
      };
      return ProcessResult(0, 0, jsonEncode(payload), '');
    }
    return switch (action) {
      'help' => ProcessResult(0, 0, 'Moonlight Embedded 2.7.1', ''),
      'list' => ProcessResult(0, 0, 'Connecting to 10.0.0.5...', ''),
      _ => throw StateError('unexpected moonlight action $action'),
    };
  }
}

EmbeddedMoonlightBackend _backend() {
  final recorder = _Recorder();
  return EmbeddedMoonlightBackend(
    client: MoonlightClient(
      executable: 'moonlight',
      processRunner: recorder.run,
    ),
    helper: MoonlightHelperClient(
      executable: 'launcher-moonlight-helper',
      runner: recorder.run,
    ),
  );
}

void main() {
  test('routes each intention to the right Linux tool', () async {
    final backend = _backend();
    const profile = MoonlightProfile(
      id: '1080p60',
      label: '1080p · 60 FPS',
      width: 1920,
      height: 1080,
      fps: 60,
      bitrateKbps: 20000,
    );

    expect(await backend.version(), '2.7.1');
    expect(await backend.discoverHost(), '10.0.0.5');
    expect((await backend.applications('10.0.0.5')).single.title, 'Desktop');
    // Box art crosses the contract as bytes, never as a path.
    expect((await backend.artwork('10.0.0.5', 42))?.bytes, _png);
    await backend.pair('10.0.0.5', pin: '0427');

    final launch = backend.streamLaunch(
      host: '10.0.0.5',
      application: 'Desktop',
      profile: profile,
    );
    expect(launch.executable, 'moonlight');
    expect(launch.arguments.take(4), ['stream', '-width', '1920', '-height']);
    expect(launch.arguments, containsAllInOrder(['-app', 'Desktop']));
  });

  test('pairing refuses a missing PIN instead of calling the helper', () async {
    final backend = _backend();
    await expectLater(
      backend.pair('10.0.0.5'),
      throwsA(isA<MoonlightException>()),
    );
  });

  test('translates helper failures into the contract exception', () async {
    final backend = EmbeddedMoonlightBackend(
      helper: MoonlightHelperClient(
        executable: 'launcher-moonlight-helper',
        runner: (_, __) async => ProcessResult(1, 1, '', 'Sunshine offline'),
      ),
    );

    await expectLater(
      backend.applications('10.0.0.5'),
      throwsA(
        isA<MoonlightException>().having(
          (error) => error.message,
          'message',
          contains('Sunshine offline'),
        ),
      ),
    );
  });

  test('resolveExecutable always yields a runnable name', () {
    final executable = EmbeddedMoonlightBackend.resolveExecutable();
    expect(executable, endsWith('moonlight'));
  });

  test('an unimplemented platform fails with a readable message', () async {
    expect(
      () => const UnsupportedMoonlightBackend().streamLaunch(
        host: 'h',
        application: 'a',
        profile: const MoonlightProfile(
          id: 'p',
          label: 'p',
          width: 1280,
          height: 720,
          fps: 60,
          bitrateKbps: 10000,
        ),
      ),
      throwsA(
        isA<MoonlightException>().having(
          (error) => error.message,
          'message',
          contains('No Moonlight backend'),
        ),
      ),
    );
    await expectLater(
      const UnsupportedMoonlightBackend().applications('h'),
      throwsA(isA<MoonlightException>()),
    );
  });
}

const _png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
