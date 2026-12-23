// The launch options of a Steam game, managed from the launcher.
//
// Steam starts the game, so a wrapper or a variable can only go through its
// launch options. They receive one fixed command, `steam-run <appid>`, placed
// before `%command%`; what it does is decided at each launch, by a "plan" file
// written just before and erased by the script as it reads it. Without a plan
// (a game started from Steam itself), the script only starts the game.
//
// Steam keeps `localconfig.vdf` in memory and writes it again as it quits: it
// is edited only while no client runs, after a copy.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/application/sources/vdf.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/vdf_edit.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class SteamLaunchOptions {
  SteamLaunchOptions({
    required this.steamRoots,
    required this.scriptPath,
    required this.stateDirectory,
    DateTime Function() now = DateTime.now,
  }) : _now = now;

  factory SteamLaunchOptions.forEnvironment(Map<String, String> environment) {
    String base(String name, List<String> fallback) {
      final value = environment[name];
      return value != null && value.isNotEmpty
          ? value
          : p.joinAll([environment['HOME'] ?? '/', ...fallback]);
    }

    final data = base('XDG_DATA_HOME', ['.local', 'share']);
    return SteamLaunchOptions(
      steamRoots: [
        p.join(data, 'Steam'),
        p.join(environment['HOME'] ?? '/', '.steam', 'steam'),
      ],
      scriptPath: p.join(data, 'switch-launcher', 'steam-run'),
      stateDirectory: p.join(
        base('XDG_STATE_HOME', ['.local', 'state']),
        'switch-launcher',
        'steam',
      ),
    );
  }

  static const _copiesKept = 5;

  /// SteamID64 of the account 0.
  static final _firstAccount = BigInt.parse('76561197960265728');

  final List<String> steamRoots;
  final String scriptPath;

  /// Plans and copies of Steam's file.
  final String stateDirectory;
  final DateTime Function() _now;

  File _plan(int appId) => File(p.join(stateDirectory, '$appId.plan'));

  /// Makes Steam's next start of [appId] go through [wrapper] with
  /// [environment]; both empty, takes our command out of its options. Returns
  /// what prevented it, null when nothing did.
  Future<StoreOptionsIssue?> arrange(
    int appId, {
    required List<String> wrapper,
    required Map<String, String> environment,
    required bool Function() clientRunning,
  }) async {
    final wanted = wrapper.isNotEmpty || environment.isNotEmpty;
    try {
      await release(appId);
      final file = await _localConfig();
      if (file == null) return wanted ? StoreOptionsIssue.unavailable : null;
      // Byte for byte: Steam's file is not always valid UTF-8.
      final text = latin1.decode(await file.readAsBytes());
      final path = [
        'UserLocalConfigStore',
        'Software',
        'Valve',
        'Steam',
        'apps',
        '$appId',
      ];
      final current = readVdfValue(text, path, 'LaunchOptions') ?? '';
      final hook = _hook(appId);
      final present = current.contains('$hook ');
      // An option of ours must never point at nothing: the game would not
      // start anymore, even from Steam.
      if (wanted || present) await _installScript();
      if (wanted != present) {
        final next = wanted
            ? addToLaunchOptions(current, hook)
            : removeFromLaunchOptions(current, hook);
        if (next == null) return StoreOptionsIssue.tooComplex;
        if (clientRunning()) {
          return wanted ? StoreOptionsIssue.storeRunning : null;
        }
        final edited = writeVdfValue(text, path, 'LaunchOptions', next);
        if (edited == null) {
          return wanted ? StoreOptionsIssue.unavailable : null;
        }
        await _replace(file, edited);
        Log.process.info(
          'steam game $appId: launch options '
          '${wanted ? 'now go through' : 'no longer go through'} steam-run',
        );
      }
      if (wanted) await _writePlan(appId, wrapper, environment);
      return null;
    } on FileSystemException catch (e) {
      Log.process.warning('steam game $appId: launch options not set', e);
      return wanted ? StoreOptionsIssue.unavailable : null;
    }
  }

  /// Whether Steam ran our command for the last [arrange].
  Future<bool> wasRead(int appId) async => !await _plan(appId).exists();

  /// Forgets a plan that was not read.
  Future<void> release(int appId) async {
    try {
      await _plan(appId).delete();
    } on PathNotFoundException {
      // Read, or never written.
    }
  }

  String _hook(int appId) {
    // Bytes of the UTF-8 path, like the rest of the text.
    final path = latin1.decode(utf8.encode(scriptPath));
    final plain = RegExp(r'^[\w./-]+$').hasMatch(path);
    return '${plain ? path : "'${path.replaceAll("'", r"'\''")}'"} $appId';
  }

  Future<void> _writePlan(
    int appId,
    List<String> wrapper,
    Map<String, String> environment,
  ) async {
    final lines = [
      for (final MapEntry(:key, :value) in environment.entries)
        'env $key=$value',
      // The script puts each one before the previous.
      for (final argument in wrapper.reversed) 'run $argument',
    ];
    if (lines.any((line) => line.contains('\n'))) {
      throw const FileSystemException('line break in a value');
    }
    final plan = _plan(appId);
    await plan.parent.create(recursive: true);
    await plan.writeAsString('${lines.join('\n')}\n', flush: true);
  }

  Future<void> _installScript() async {
    final file = File(scriptPath);
    final content = script(stateDirectory);
    if (await file.exists() && await file.readAsString() == content) return;
    await atomicWriteString(
      scriptPath,
      content,
      beforeRename: (partialPath) async {
        final chmod = await Process.run('chmod', ['755', partialPath]);
        if (chmod.exitCode != 0) {
          throw FileSystemException('chmod failed', partialPath);
        }
      },
    );
  }

  static String script(String stateDirectory) =>
      '''
#!/bin/sh
# Written by switch_launcher, called by Steam: steam-run <appid> <command>.
# Applies what the launcher prepared for this start, then becomes the game.
plan='${stateDirectory.replaceAll("'", r"'\''")}'/"\$1.plan"
shift
if [ -r "\$plan" ]; then
  while IFS= read -r line; do
    case \$line in
      'env '*) export "\${line#env }" ;;
      'run '*) set -- "\${line#run }" "\$@" ;;
    esac
  done < "\$plan"
  rm -f "\$plan"
fi
exec "\$@"
''';

  /// Settings of the account in use; null when it cannot be told.
  Future<File?> _localConfig() async {
    for (final root in steamRoots) {
      final accounts = Directory(p.join(root, 'userdata'));
      if (!await accounts.exists()) continue;
      final account = await _account(root) ?? await _onlyAccount(accounts);
      if (account == null) return null;
      final file = File(
        p.join(accounts.path, account, 'config', 'localconfig.vdf'),
      );
      return await file.exists() ? file : null;
    }
    return null;
  }

  Future<String?> _account(String root) async {
    try {
      final users = vdfMap(
        parseVdf(
          await File(p.join(root, 'config', 'loginusers.vdf')).readAsString(),
        ),
        'users',
      );
      for (final MapEntry(:key, :value) in (users ?? const {}).entries) {
        final id = BigInt.tryParse(key);
        if (id != null &&
            value is VdfMap &&
            vdfString(value, 'MostRecent') == '1') {
          return '${id - _firstAccount}';
        }
      }
    } on FileSystemException {
      // Never logged in from here.
    } on FormatException {
      // Unreadable: the only account, if there is one.
    }
    return null;
  }

  Future<String?> _onlyAccount(Directory accounts) async {
    final names = [
      await for (final entry in accounts.list())
        if (entry is Directory) p.basename(entry.path),
    ].where((name) => name != '0' && int.tryParse(name) != null);
    return names.length == 1 ? names.single : null;
  }

  Future<void> _replace(File file, String text) async {
    final copies = Directory(p.join(stateDirectory, 'copies'));
    await copies.create(recursive: true);
    final stamp = _now().toUtc().toIso8601String().replaceAll(':', '-');
    await file.copy(p.join(copies.path, 'localconfig-$stamp.vdf'));
    // A copy first: it keeps the permissions of Steam's file.
    final partial = await file.copy('${file.path}.switch-launcher');
    await partial.writeAsBytes(latin1.encode(text), flush: true);
    await partial.rename(file.path);

    final kept = [
      await for (final entry in copies.list())
        if (entry is File && p.basename(entry.path).startsWith('localconfig-'))
          entry,
    ]..sort((a, b) => b.path.compareTo(a.path));
    for (final old in kept.skip(_copiesKept)) {
      await old.delete();
    }
  }
}

const _command = '%command%';

/// [options] with [hook] right before the game's command; null when it is not
/// there exactly once, on its own.
String? addToLaunchOptions(String options, String hook) {
  final text = options.trim();
  final parts = text.split(_command);
  // Without `%command%`, Steam reads the options as arguments of the game.
  if (parts.length == 1) return '$hook $_command $text'.trim();
  if (parts.length > 2) return null;
  final [before, after] = parts;
  final alone =
      (before.isEmpty || before.endsWith(' ')) &&
      (after.isEmpty || after.startsWith(' '));
  final quoted =
      '"'.allMatches(before).length.isOdd ||
      "'".allMatches(before).length.isOdd;
  return alone && !quoted ? '$before$hook $_command$after' : null;
}

String removeFromLaunchOptions(String options, String hook) {
  final text = options.replaceAll('$hook ', '').trim();
  // The same as no `%command%` at all.
  return text.startsWith(_command)
      ? text.substring(_command.length).trim()
      : text;
}

/// The Proton chosen in Steam for a game, else the one for all games.
class SteamCompatTools {
  SteamCompatTools(this.steamRoots);

  final List<String> steamRoots;
  DateTime? _read;
  VdfMap _tools = const {};

  Future<String?> toolFor(int appId) async {
    for (final root in steamRoots) {
      final file = File(p.join(root, 'config', 'config.vdf'));
      try {
        final modified = await file.lastModified();
        if (modified != _read) {
          VdfMap? map = parseVdf(await file.readAsString());
          for (final key in const [
            'InstallConfigStore',
            'Software',
            'Valve',
            'Steam',
            'CompatToolMapping',
          ]) {
            map = map == null ? null : vdfMap(map, key);
          }
          _tools = map ?? const {};
          _read = modified;
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        return null;
      }
      for (final id in ['$appId', '0']) {
        final tool = vdfMap(_tools, id);
        final name = tool == null ? null : vdfString(tool, 'name');
        if (name != null && name.isNotEmpty) return name;
      }
      return null;
    }
    return null;
  }
}
