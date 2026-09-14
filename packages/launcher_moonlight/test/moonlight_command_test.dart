import 'dart:io';

import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:test/test.dart';

void main() {
  test('builds a Moonlight Embedded stream command', () {
    final command = MoonlightCommand.stream(
      host: 'gaming-pc.local',
      application: 'Steam Big Picture',
      profile: MoonlightProfile.presets[1],
    );

    expect(command.processArguments, [
      'stream',
      '-width',
      '1920',
      '-height',
      '1080',
      '-fps',
      '60',
      '-bitrate',
      '20000',
      '-codec',
      'auto',
      '-quitappafter',
      '-app',
      'Steam Big Picture',
      'gaming-pc.local',
    ]);
  });

  test('detects the embedded version', () async {
    final client = MoonlightClient(processRunner: (_, __) async {
      return ProcessResult(1, 0, '', 'Moonlight Embedded 2.7.1\nUsage:');
    });

    expect(await client.version(), '2.7.1');
  });

  test('discovers the Sunshine address from Moonlight output', () async {
    final client = MoonlightClient(processRunner: (_, __) async {
      return ProcessResult(
        1,
        0,
        'Searching for server...\nConnecting to gaming-pc.local...\n',
        '',
      );
    });

    expect(await client.discoverHost(), 'gaming-pc.local');
  });

  test('reports failed commands', () async {
    final client = MoonlightClient(processRunner: (_, __) async {
      return ProcessResult(1, 2, '', 'Host not found');
    });

    expect(
      () => client.run(MoonlightCommand.list('offline-host')),
      throwsA(isA<MoonlightException>()),
    );
  });
}
