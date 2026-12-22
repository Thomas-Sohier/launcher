// MAKO on Linux. `mako-launch` puts its Vulkan layer in the game, then becomes
// the game (`exec`): same process, same group. The layer reads a TOML profile
// and re-reads it whenever the file changes, which is how a running game
// follows the quick menu. The launcher owns a file of its own
// (`MAKO_CONFIG`), so the player's MAKO profiles are never touched.
//
// A Flatpak application does not see the layer of the machine: it needs MAKO's
// own Flatpak extension, turned on through options of `flatpak run`. They last
// for that launch; nothing is written in the application's permissions
// (`flatpak override`). Source: MAKO, engine/docs/FLATPAK-GUIDE.md.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_programs.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';

class LinuxMako implements EnhancementPort {
  LinuxMako({
    required Map<String, String> environment,
    Future<bool> Function(String path)? exists,
    Future<void> Function(String path, String content)? write,
    FlatpakInstallations? flatpak,
  }) : _environment = environment,
       _exists = exists ?? isFile,
       _write = write ?? _replace,
       _flatpak = flatpak ?? FlatpakInstallations.of(environment);

  /// Name of the only profile of the file; one game runs at a time.
  static const profile = 'switch-launcher';

  /// Name of the Flatpak extension, and of its directory in the sandbox.
  static const _layer = 'makorender';

  final Map<String, String> _environment;
  final Future<bool> Function(String path) _exists;
  final Future<void> Function(String path, String content) _write;
  final FlatpakInstallations _flatpak;

  @override
  Enhancement get system => mako;

  /// Where the installer puts it (`~/.local/bin`), else the `PATH`.
  Future<String?> _launcher() {
    final home = _environment['HOME'];
    return findProgram(
      'mako-launch',
      _environment,
      _exists,
      first: [if (home != null) p.join(home, '.local', 'bin')],
    );
  }

  /// In a directory of its own, the only one shown to a Flatpak application.
  String get configPath {
    final root = launcherStateRoot(_environment, homeFallback: '/');
    return p.join(root, 'mako', 'mako.toml');
  }

  @override
  Future<EnhancementStatus> status() async => await _launcher() != null
      ? EnhancementStatus.detected
      : EnhancementStatus.notInstalled;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async =>
      option != makoFlatpak || (await _flatpak.layerVersions(_layer)).isNotEmpty
      ? EnhancementStatus.detected
      : EnhancementStatus.notInstalled;

  /// The application id of `flatpak run <options> <id> …`, else null.
  static String? _flatpakApp(ApplicationLaunchSpec spec) =>
      p.basename(spec.executable) == 'flatpak' &&
          spec.arguments.firstOrNull == 'run'
      ? spec.arguments.skip(1).where((a) => !a.startsWith('-')).firstOrNull
      : null;

  /// Any program of the machine will do: the layer stays idle in one that does
  /// not use Vulkan.
  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async {
    if (spec.steamAppId != null) {
      return values.isOn(makoSteam) ? null : 'Off for Steam games';
    }
    final app = _flatpakApp(spec);
    if (app == null) return null;
    if (!values.isOn(makoFlatpak)) return 'Off for Flatpak applications';
    final installed = await _flatpak.layerVersions(_layer);
    if (installed.isEmpty) return 'MAKO’s Flatpak extension is not installed';
    final loaded = await _flatpak.layerVersionsFor(app);
    return loaded.any(installed.contains)
        ? null
        : 'MAKO’s Flatpak extension has another version';
  }

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async {
    if (!values.isOn(makoLoad)) return spec;
    final launcher = await _launcher();
    if (launcher == null) return spec;
    await update(values);
    if (_flatpakApp(spec) != null) {
      return spec.copyWith(
        arguments: ['run', ..._flatpakOptions, ...spec.arguments.skip(1)],
      );
    }
    final environment = {
      ...spec.environment,
      'MAKO_CONFIG': configPath,
      'MAKO_PROFILE': profile,
    };
    if (spec.steamAppId != null) {
      return spec.copyWith(
        wrapper: [launcher, '--', ...spec.wrapper],
        environment: environment,
      );
    }
    return spec.copyWith(
      executable: launcher,
      arguments: ['--', spec.executable, ...spec.arguments],
      environment: environment,
    );
  }

  List<String> get _flatpakOptions => [
    '--filesystem=${p.dirname(configPath)}:rw',
    for (final MapEntry(:key, :value) in {
      'MAKO_CONFIG': configPath,
      'MAKO_PROFILE': profile,
      'ENABLE_MAKO': '1',
      'VK_IMPLICIT_LAYER_PATH':
          // A path inside the Flatpak sandbox: always POSIX.
          p.posix.join(
            '/usr/lib/extensions/vulkan',
            _layer,
            'share/vulkan/implicit_layer.d',
          ),
      'WINE_DISABLE_VK_CHILD_WINDOW_RENDERING_HACK': '1',
      'MAKO_DISABLE_HDR_EXPOSURE': '1',
      // Layers that would generate or hold frames as well.
      'DISABLE_LSFG': '1',
      'DISABLE_LSFGVK': '1',
      'DISABLE_GAMESCOPE_WSI': '1',
      'DISABLE_VKBASALT': '1',
    }.entries)
      '--env=$key=$value',
    for (final name in const [
      'ENABLE_GAMESCOPE_WSI',
      'ENABLE_VKBASALT',
      'DXVK_HDR',
      'VK_ADD_IMPLICIT_LAYER_PATH',
    ])
      '--unset-env=$name',
  ];

  @override
  Future<void> update(EnhancementValues values) async {
    try {
      await _write(configPath, config(values));
    } on FileSystemException {
      throw const EnhancementException('The MAKO profile could not be written');
    }
  }

  /// The profile for [values] (format 2 of MAKO's `conf.toml`). Turning the
  /// layer off for a running game only pauses it.
  static String config(EnhancementValues values) {
    final output = values[makoOutput];
    final enabled = values.isOn(makoLoad) && output != 'off';
    final multiplier = output.startsWith('x') ? output.substring(1) : null;
    final target = int.tryParse(output);
    return [
      'version = 2',
      '',
      '[global]',
      'allow_fp16 = true',
      '',
      '[[profile]]',
      'name = "$profile"',
      'active_in = []',
      // Room for the generated frames, asked for even while paused.
      'frame_generation_provisioned = true',
      'frame_generation_enabled = $enabled',
      'multiplier = ${multiplier ?? 2}',
      'adaptive = ${enabled && multiplier == null}',
      if (target != null) 'target_fps = $target',
      'adaptive_target_refresh_rate = ${output == 'screen'}',
      'mako_fg_mode = "${values[makoQuality]}"',
      'overlay = ${values.isOn(makoOverlay)}',
      '',
    ].join('\n');
  }

  /// Written aside then renamed: the layer never reads half a file.
  static Future<void> _replace(String path, String content) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final partial = File('$path.part');
    await partial.writeAsString(content, flush: true);
    await partial.rename(path);
  }
}
