// Native Mini-OSD selection (single platform switch for `NativeOsdPort`).

import 'dart:async';
import 'dart:io' as io;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/notifications/native_osd_port.dart';

/// Environment variable pointing to the opt-in `switch-launcherd` OSD socket.
const String kOsdSocketEnvVar = 'SWITCH_LAUNCHER_OSD_SOCK';

/// Socket of the native Mini-OSD (`SWITCH_LAUNCHER_OSD_SOCK`), or null.
final osdSocketPathProvider = Provider<String?>((ref) {
  final path = ref.watch(compositorEnvironmentProvider)[kOsdSocketEnvVar];
  return path == null || path.isEmpty ? null : path;
});

/// IPC client over the Unix socket (overridable in tests to avoid real ones).
final daemonClientFactoryProvider = Provider<NativeOsdClientFactory>(
  (_) =>
      (socketPath) async => DaemonClient(
        connector: () => UnixSocketDaemonTransport.connect(socketPath),
      ),
);

/// Selects the native OSD implementation; falls back to [UnsupportedNativeOsd]
/// off Linux or when no OSD socket is configured.
final nativeOsdPortProvider = Provider<NativeOsdPort>((ref) {
  final socketPath = ref.watch(osdSocketPathProvider);
  if (!io.Platform.isLinux || socketPath == null || socketPath.isEmpty) {
    return const UnsupportedNativeOsd();
  }
  final clientFactory = ref.watch(daemonClientFactoryProvider);
  final osd = DaemonNativeOsd(
    socketPath: socketPath,
    clientFactory: clientFactory,
  );
  ref.onDispose(() => unawaited(osd.dispose()));
  return osd;
});
