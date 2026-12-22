// What the running application consumes. The only file choosing the backend.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/lifecycle/linux/cgroup_usage.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/usage_port.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

final usagePortProvider = Provider<UsagePort>(
  (_) => Platform.isLinux ? CgroupUsage() : const UnsupportedUsage(),
);

/// The processes of the application [String] while it is the running one.
final runningScopeProvider = Provider<ProcessScope? Function(String)>(
  (ref) => (appId) {
    final active = ref.read(appControllerProvider)?.active;
    return active?.entry.id == appId ? active?.scope : null;
  },
);
