import 'dart:io';

import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

void main() {
  test('parseWpctlVolumeState parses volume, mute and rejects garbage', () {
    expect(parseWpctlVolumeState('Volume: 0.45'), (volume: 0.45, muted: false));
    expect(parseWpctlVolumeState('Volume: 0.30 [MUTED]'), (
      volume: 0.30,
      muted: true,
    ));
    expect(parseWpctlVolumeState('Volume: 1.50'), (volume: 1.0, muted: false));
    expect(parseWpctlVolumeState('garbage'), isNull);
  });

  test('argv builders produce fixed literals', () {
    expect(PipeWireCli.statusArgv, ['wpctl', 'status']);
    expect(PipeWireCli.dumpArgv, ['pw-dump']);
    expect(PipeWireCli.setDefaultArgv('42'), ['wpctl', 'set-default', '42']);
    expect(PipeWireCli.volumeGetArgv(), [
      'wpctl',
      'get-volume',
      '@DEFAULT_AUDIO_SINK@',
    ]);
    expect(PipeWireCli.volumeSetArgv(0.456), [
      'wpctl',
      'set-volume',
      '@DEFAULT_AUDIO_SINK@',
      '0.46',
    ]);
    expect(PipeWireCli.volumeMuteArgv(muted: true), [
      'wpctl',
      'set-mute',
      '@DEFAULT_AUDIO_SINK@',
      '1',
    ]);
    expect(PipeWireCli.microphoneGetArgv, [
      'wpctl',
      'get-volume',
      '@DEFAULT_AUDIO_SOURCE@',
    ]);
    expect(PipeWireCli.microphoneSetArgv(on: true), [
      'wpctl',
      'set-mute',
      '@DEFAULT_AUDIO_SOURCE@',
      '0',
    ]);
    expect(PipeWireCli.microphoneSetArgv(on: false), [
      'wpctl',
      'set-mute',
      '@DEFAULT_AUDIO_SOURCE@',
      '1',
    ]);
  });

  test('probe prevents spawning when wpctl or pw-dump is missing', () async {
    var spawned = false;
    final cli = PipeWireCli(
      probe: ProgramProbe(
        environment: const {'PATH': '/usr/bin'},
        exists: (_) async => false,
      ),
      runner: (_, _) async {
        spawned = true;
        return ProcessResult(0, 0, '', '');
      },
    );

    expect(await cli.hasWpctl(), isFalse);
    expect(await cli.hasPwDump(), isFalse);
    expect(await cli.getVolumeState(), isNull);
    expect(await cli.getMicrophoneState(), isNull);
    expect(await cli.readStatus(), isNull);
    expect(await cli.readDump(), isNull);
    await expectLater(cli.setVolume(0.5), throwsA(isA<CommandException>()));
    await expectLater(
      cli.setMute(muted: true),
      throwsA(isA<CommandException>()),
    );
    await expectLater(
      cli.setMicrophone(on: true),
      throwsA(isA<CommandException>()),
    );
    await expectLater(cli.setDefault('10'), throwsA(isA<CommandException>()));
    expect(spawned, isFalse);
  });

  test('reads and writes go through the runner with expected args', () async {
    final calls = <List<String>>[];
    final cli = PipeWireCli(
      runner: (exe, args) async {
        calls.add([exe, ...args]);
        return ProcessResult(0, 0, 'Volume: 0.75 [MUTED]\n', '');
      },
    );

    expect(await cli.getVolumeState(), (volume: 0.75, muted: true));
    expect(await cli.getMicrophoneState(), (volume: 0.75, muted: true));
    await cli.setVolume(0.5);
    await cli.setMute(muted: false);
    await cli.setMicrophone(on: true);
    await cli.setDefault('71');

    expect(calls, [
      ['wpctl', 'get-volume', '@DEFAULT_AUDIO_SINK@'],
      ['wpctl', 'get-volume', '@DEFAULT_AUDIO_SOURCE@'],
      ['wpctl', 'set-volume', '@DEFAULT_AUDIO_SINK@', '0.50'],
      ['wpctl', 'set-mute', '@DEFAULT_AUDIO_SINK@', '0'],
      ['wpctl', 'set-mute', '@DEFAULT_AUDIO_SOURCE@', '0'],
      ['wpctl', 'set-default', '71'],
    ]);
  });
}
