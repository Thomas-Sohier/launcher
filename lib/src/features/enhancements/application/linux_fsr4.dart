// FSR 4 on Linux: variables read by GE-Proton (`PROTON_FSR4_UPGRADE`, README
// § Enabling FSR 4), for the games started
// through `umu-run` and the Steam games that use GE-Proton.

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_programs.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/fsr4.dart';

class LinuxFsr4 implements EnhancementPort {
  const LinuxFsr4({
    required String Function() windowsRunner,
    required Map<String, String> environment,
    Future<bool> Function(String path)? exists,
    Future<String?> Function(int appId)? steamCompatTool,
  }) : _windowsRunner = windowsRunner,
       _environment = environment,
       _exists = exists ?? isFile,
       _steamCompatTool = steamCompatTool;

  /// `exe_runner`, read late: it can be edited while the launcher runs.
  final String Function() _windowsRunner;
  final Map<String, String> _environment;
  final Future<bool> Function(String path) _exists;

  /// Name of the Proton that Steam uses for a game.
  final Future<String?> Function(int appId)? _steamCompatTool;

  @override
  Enhancement get system => fsr4;

  static bool _isUmu(String executable) => p.basename(executable) == 'umu-run';

  @override
  Future<EnhancementStatus> status() async {
    final runner = _windowsRunner();
    final configured = _isUmu(runner);
    final installed = configured && p.isAbsolute(runner)
        ? await _exists(runner)
        : await findProgram('umu-run', _environment, _exists) != null;
    if (!installed) return EnhancementStatus.notInstalled;
    return configured ? EnhancementStatus.detected : EnhancementStatus.notSetUp;
  }

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async =>
      EnhancementStatus.detected;

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async {
    if (spec.steamAppId case final appId?) {
      if (!values.isOn(fsr4Steam)) return 'Off for Steam games';
      final name = await _steamCompatTool?.call(appId);
      final tool = name?.toLowerCase() ?? '';
      return tool.contains('ge-proton') || tool.contains('proton-ge')
          ? null
          : 'Choose GE-Proton for this game in Steam';
    }
    return _isUmu(spec.executable) ? null : 'Only for Windows games';
  }

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async {
    if (!values.isOn(fsr4Upgrade)) return spec;
    return spec.copyWith(
      environment: {
        ...spec.environment,
        // A version or a library chosen for the whole session wins.
        if (!_environment.containsKey('PROTON_FSR4_UPGRADE'))
          'PROTON_FSR4_UPGRADE': '1',
        if (values.isOn(fsr4Indicator)) 'PROTON_FSR4_INDICATOR': '1',
      },
    );
  }

  /// Proton reads its variables once, at the start.
  @override
  Future<void> update(EnhancementValues values) async {}
}
