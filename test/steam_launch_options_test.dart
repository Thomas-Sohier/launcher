// The launch options of Steam games: the edit of Steam's file, the script it
// calls, and what a launch reports.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/vdf/vdf.dart';
import 'package:switch_launcher/src/shared/vdf/vdf_edit.dart';

const _path = ['UserLocalConfigStore', 'Software', 'Valve', 'Steam', 'apps'];

String _config({String prey = '', String friend = 'Zo\u00e9'}) =>
    '"UserLocalConfigStore"\n'
    '{\n'
    '\t"friends"\n\t{\n\t\t"PersonaName"\t\t"$friend { \\"x\\" }"\n\t}\n'
    '\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n'
    '\t\t\t\t"apps"\n\t\t\t\t{\n'
    '\t\t\t\t\t"480490"\n\t\t\t\t\t{\n'
    '\t\t\t\t\t\t"LastPlayed"\t\t"1766400000"\n$prey'
    '\t\t\t\t\t}\n'
    '\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n'
    '}\n';

String _line(String value) => '\t\t\t\t\t\t"LaunchOptions"\t\t"$value"\n';

class _NoSignals implements PosixSignals {
  @override
  bool pidAlive(int pid) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  group('edit', () {
    final game = [..._path, '480490'];

    test('adds, replaces and reads a value, the rest untouched', () {
      final added = writeVdfValue(
        _config(),
        game,
        'LaunchOptions',
        'a "b" \\c',
      );
      expect(added, _config(prey: _line(r'a \"b\" \\c')));
      expect(readVdfValue(added!, game, 'launchoptions'), 'a "b" \\c');
      expect(
        writeVdfValue(added, game, 'LaunchOptions', 'x'),
        _config(prey: _line('x')),
      );
      expect(readVdfValue(_config(), game, 'LaunchOptions'), isNull);
    });

    test('adds the block of a game never set', () {
      final text = writeVdfValue(
        _config(),
        [..._path, '12'],
        'LaunchOptions',
        'x',
      )!;
      VdfMap map = parseVdf(text);
      for (final key in _path) {
        map = vdfMap(map, key)!;
      }
      expect(vdfString(vdfMap(map, '12')!, 'LaunchOptions'), 'x');
      expect(vdfString(vdfMap(map, '480490')!, 'LastPlayed'), '1766400000');
    });

    test('gives up on a file it does not understand', () {
      for (final text in ['', '"Other" { }', _config().substring(0, 150)]) {
        expect(writeVdfValue(text, game, 'LaunchOptions', 'x'), isNull);
      }
    });
  });

  test('our command goes right before the game, and leaves no trace', () {
    const hook = '/h/steam-run 12';
    for (final (before, after) in const [
      ('', '$hook %command%'),
      ('-novid -w 1280', '$hook %command% -novid -w 1280'),
      ('A=1 gamemoderun %command% -x', 'A=1 gamemoderun $hook %command% -x'),
    ]) {
      expect(addToLaunchOptions(before, hook), after);
      expect(removeFromLaunchOptions(after, hook), before);
    }
    for (final options in [
      '%command% ; %command%',
      'bash -c "x %command% y"',
      r'eval $(echo "%command%" | sed s/a/b/)',
      'X=%command%',
    ]) {
      expect(addToLaunchOptions(options, hook), isNull, reason: options);
    }
  });

  group('on disk', () {
    late Directory root;
    late File config;
    late SteamLaunchOptions options;
    var running = false;
    var clock = DateTime.utc(2026, 12, 22);

    Future<StoreOptionsIssue?> arrange({
      List<String> wrapper = const [],
      Map<String, String> environment = const {},
    }) => options.arrange(
      480490,
      wrapper: wrapper,
      environment: environment,
      clientRunning: () => running,
    );
    String? saved() => readVdfValue(latin1.decode(config.readAsBytesSync()), [
      ..._path,
      '480490',
    ], 'LaunchOptions');

    setUp(() async {
      running = false;
      root = await Directory.systemTemp.createTemp("steam d'essai");
      addTearDown(() => root.delete(recursive: true));
      config = File('${root.path}/Steam/userdata/42/config/localconfig.vdf')
        ..createSync(recursive: true)
        ..writeAsStringSync(_config());
      Directory('${root.path}/Steam/userdata/0').createSync();
      options = SteamLaunchOptions(
        steamRoots: ['${root.path}/none', '${root.path}/Steam'],
        scriptPath: '${root.path}/data/steam-run',
        stateDirectory: '${root.path}/state',
        now: () => clock = clock.add(const Duration(seconds: 1)),
      );
    });

    test('written while Steam is closed, copied first, then undone', () async {
      final original = config.readAsBytesSync();
      expect(await arrange(environment: {'A': '1'}), isNull);
      expect(saved(), endsWith('480490 %command%'));
      final copies = Directory('${root.path}/state/copies').listSync();
      expect((copies.single as File).readAsBytesSync(), original);
      expect(await options.wasRead(480490), isFalse);

      // Already there: Steam may be open.
      running = true;
      expect(await arrange(environment: {'A': '2'}), isNull);
      expect(Directory('${root.path}/state/copies').listSync(), hasLength(1));

      // Off, Steam open: nothing to apply, removed another time.
      expect(await arrange(), isNull);
      expect(saved(), isNotEmpty);
      expect(await options.wasRead(480490), isTrue);
      running = false;
      expect(await arrange(), isNull);
      expect(saved(), '');
    });

    test('says what prevents it, and touches nothing', () async {
      final original = config.readAsBytesSync();
      running = true;
      expect(
        await arrange(environment: {'A': '1'}),
        StoreOptionsIssue.storeRunning,
      );
      expect(config.readAsBytesSync(), original);
      expect(await options.wasRead(480490), isTrue);

      running = false;
      config.writeAsStringSync(_config(prey: _line('%command% ; %command%')));
      expect(
        await arrange(environment: {'A': '1'}),
        StoreOptionsIssue.tooComplex,
      );
      // Two accounts, none marked as the last one.
      Directory('${root.path}/Steam/userdata/43').createSync();
      expect(
        await arrange(environment: {'A': '1'}),
        StoreOptionsIssue.unavailable,
      );
      expect(await arrange(), isNull);
    });

    test('the last account that logged in is the one', () async {
      File('${root.path}/Steam/userdata/43/config/localconfig.vdf')
        ..createSync(recursive: true)
        ..writeAsStringSync(_config());
      File('${root.path}/Steam/config/loginusers.vdf')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '"users" { "76561197960265771" { "MostRecent" "0" } '
          '"76561197960265770" { "MostRecent" "1" } }',
        );
      expect(await arrange(environment: {'A': '1'}), isNull);
      expect(saved(), isNotNull);
    });

    test('keeps the five last copies', () async {
      for (var i = 0; i < 4; i++) {
        await arrange(environment: {'A': '1'});
        await arrange();
      }
      expect(Directory('${root.path}/state/copies').listSync(), hasLength(5));
    });

    test('the script applies the plan once, then only starts', () async {
      await arrange(
        environment: {'A': r'x "$HOME" `id`', 'B': "l'eau"},
        wrapper: ['/usr/bin/env', 'C=a b'],
      );
      // As Steam does: a shell, with %command% replaced.
      Future<List<String>> start() async {
        final command = saved()!.replaceFirst(
          '%command%',
          r'''sh -c 'printf "%s\n" "$A" "$B" "$C" "$1"' _ "/g/a b"''',
        );
        final result = await Process.run('sh', ['-c', command]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        return const LineSplitter().convert(result.stdout as String);
      }

      expect(await start(), [r'x "$HOME" `id`', "l'eau", 'a b', '/g/a b']);
      expect(await options.wasRead(480490), isTrue);
      expect(await start(), ['', '', '', '/g/a b']);
    }, skip: Platform.isWindows ? 'needs sh' : false);

    test('the Proton of a game, else the one for all', () async {
      final file = File('${root.path}/Steam/config/config.vdf')
        ..createSync(recursive: true);
      void write(String mapping) => file.writeAsStringSync(
        '"InstallConfigStore" { "Software" { "Valve" { "Steam" { '
        '"CompatToolMapping" { $mapping } } } } }',
      );
      write('"0" { "name" "proton_9" } "12" { "name" "GE-Proton10-25" }');
      final tools = SteamCompatTools(['${root.path}/Steam']);
      expect(await tools.toolFor(12), 'GE-Proton10-25');
      expect(await tools.toolFor(13), 'proton_9');
      // Read again once Steam has changed it.
      write('"0" { "name" "GE-Proton10-26" }');
      file.setLastModifiedSync(DateTime(2030));
      expect(await tools.toolFor(12), 'GE-Proton10-26');
      expect(await SteamCompatTools(['${root.path}/none']).toolFor(12), isNull);
    });

    group('launch', () {
      late Directory proc;

      void process(int pid, List<String> argv) {
        final dir = Directory('${proc.path}/$pid')..createSync(recursive: true);
        File('${dir.path}/stat').writeAsStringSync(
          '$pid (x) S 1 1 1 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 ${1000 + pid} 0',
        );
        File(
          '${dir.path}/cmdline',
        ).writeAsStringSync('${argv.join('\u0000')}\u0000');
      }

      Future<ProcessLaunch> launch({
        required bool steamReads,
        Map<String, String> environment = const {'A': '1'},
      }) =>
          LinuxProcess(
            environment: const {'DISPLAY': ':2'},
            signals: _NoSignals(),
            proc: ProcFs(root: proc.path),
            steamOptions: options,
            pollInterval: const Duration(milliseconds: 5),
            waitExit: (_) async => false,
            startDetached: (_, _, _) async {
              // The options are in place before Steam starts.
              if (environment.isNotEmpty) {
                expect(saved(), contains('steam-run'));
              }
              if (steamReads) await options.release(480490);
              process(600, ['/x/reaper', 'SteamLaunch', 'AppId=480490', '--']);
            },
          ).launch(
            CatalogApplicationAdapter(
              namespace: 'steam',
              sourceId: '480490',
              title: 'Prey',
              launchSpec: ApplicationLaunchSpec(
                executable: 'steam',
                steamAppId: 480490,
                environment: environment,
              ),
            ),
          );

      setUp(() => proc = Directory('${root.path}/proc')..createSync());

      test('nothing to report when Steam ran our command', () async {
        expect((await launch(steamReads: true)).storeIssue, isNull);
      });

      test('says so when Steam dropped it', () async {
        expect(
          (await launch(steamReads: false)).storeIssue,
          StoreOptionsIssue.ignored,
        );
        expect(await options.wasRead(480490), isTrue);
      });

      test('a game without enhancements keeps its options', () async {
        final original = config.readAsBytesSync();
        final result = await launch(steamReads: false, environment: const {});
        expect(result.storeIssue, isNull);
        expect(config.readAsBytesSync(), original);
        expect(File('${root.path}/data/steam-run').existsSync(), isFalse);
      });
    });
  });
}
