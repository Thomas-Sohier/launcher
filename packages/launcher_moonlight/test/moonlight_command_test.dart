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

  test('adds advanced streaming options to the CLI command', () {
    final profile = MoonlightProfile.presets.first.copyWith(
      codec: MoonlightCodec.h265,
      hdr: true,
      rotation: 90,
      remote: MoonlightRemote.yes,
      localAudio: true,
      surround: MoonlightSurround.fiveOne,
      allowGameSettings: false,
      allowUnsupported: false,
      quitAppAfter: false,
      viewOnly: true,
      mouseEmulation: false,
      windowed: true,
      platform: MoonlightPlatform.sdl,
      logLevel: MoonlightLogLevel.debug,
    );
    final arguments = MoonlightCommand.stream(
      host: 'host',
      application: 'Desktop',
      profile: profile,
    ).processArguments;

    expect(
        arguments,
        containsAll([
          '-debug',
          '-rotate',
          '90',
          '-remote',
          'yes',
          '-hdr',
          '-localaudio',
          '-surround',
          '5.1',
          '-nosops',
          '-nounsupported',
          '-viewonly',
          '-nomouseemulation',
          '-windowed',
          '-platform',
          'sdl',
        ]));
    expect(arguments, isNot(contains('-quitappafter')));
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

  test('pairs using an explicit four-digit PIN', () async {
    late List<String> arguments;
    final client = MoonlightClient(processRunner: (_, args) async {
      arguments = args;
      return ProcessResult(1, 0, 'Succesfully paired\n', '');
    });

    await client.pair('gaming-pc.local', '0427');
    expect(arguments, ['pair', '-pin', '0427', 'gaming-pc.local']);
  });

  test('rejects an invalid pairing PIN', () async {
    final client = MoonlightClient();
    expect(() => client.pair('gaming-pc.local', '42'),
        throwsA(isA<MoonlightException>()));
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
