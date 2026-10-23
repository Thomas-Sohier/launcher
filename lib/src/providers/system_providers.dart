// What the About page reports about the machine, Riverpod-wrapped.
//
// This is the *only* place that knows which system backends exist, mirroring
// `networkPortProvider`. The page depends on [SystemInfo] alone; adding a
// target is `<os>_system_info.dart` plus one branch below, and its test.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/system/application/linux_system_info.dart';
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';

SystemInfoPort platformSystemInfo() {
  if (Platform.isLinux) return LinuxSystemInfo();
  // Windows and macOS backends are still to be written: the page keeps its
  // version, display and network rows.
  return const UnsupportedSystemInfo();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it so
/// no test reads the developer's `/proc` or runs `df`.
SystemInfoPort Function() createSystemInfoPort = platformSystemInfo;

final systemInfoPortProvider = Provider<SystemInfoPort>(
  (_) => createSystemInfoPort(),
);

/// One reading per session: the About page is not a system monitor. A backend
/// that fails resolves to the empty reading, never to an error the page would
/// have to special-case.
final systemInfoProvider = FutureProvider<SystemInfo>(
  (ref) => ref.watch(systemInfoPortProvider).read(),
);
