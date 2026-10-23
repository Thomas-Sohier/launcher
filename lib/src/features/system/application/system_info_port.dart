// Contract of the About page's reading of the host.
//
// Nothing above this layer may run `df` or read `/proc`: the page talks to
// [SystemInfoPort] only, and each platform gets one file next to this one,
// selected in `providers/system_providers.dart` (AGENTS.md § Portabilité).

import 'dart:io';

import 'package:switch_launcher/src/features/system/models/system_info.dart';

/// Signature of the process runner, injectable so tests never run `df`.
typedef SystemInfoProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

/// One reading of the host platform.
abstract interface class SystemInfoPort {
  /// Never throws: what cannot be read stays null in the result.
  Future<SystemInfo> read();
}

/// Platforms without a backend yet: the About page keeps its version row and
/// the display size, and the rest of the machine's details are simply absent.
class UnsupportedSystemInfo implements SystemInfoPort {
  const UnsupportedSystemInfo();

  @override
  Future<SystemInfo> read() async => const SystemInfo();
}
