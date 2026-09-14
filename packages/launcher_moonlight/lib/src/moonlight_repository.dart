import 'dart:io';

import 'package:toml/toml.dart';

import 'moonlight_config.dart';

class MoonlightRepository {
  MoonlightRepository({String? path}) : path = path ?? defaultPath();

  final String path;

  static String defaultPath() {
    final environment = Platform.environment;
    final home = environment['HOME'] ?? Directory.current.path;
    final configHome = environment['XDG_CONFIG_HOME'];
    final root = configHome != null && configHome.isNotEmpty
        ? configHome
        : '$home/.config';
    return '$root/switch-launcher/moonlight.toml';
  }

  Future<MoonlightConfig> load() async {
    final file = File(path);
    if (!await file.exists()) return MoonlightConfig(hosts: const []);
    final document = TomlDocument.parse(await file.readAsString()).toMap();
    return MoonlightConfig.fromMap(document);
  }

  Future<void> save(MoonlightConfig config) async {
    final target = File(path);
    await target.parent.create(recursive: true);
    final temporary =
        File('$path.tmp.${pid}_${DateTime.now().microsecondsSinceEpoch}');
    await temporary.writeAsString(
      '${TomlDocument.fromMap(config.toMap())}\n',
      flush: true,
    );
    await temporary.rename(path);
  }
}
