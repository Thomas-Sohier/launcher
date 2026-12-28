// Live system telemetry provider; only this file checks Platform.isLinux.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart';

SystemMonitorPort platformSystemMonitor() =>
    Platform.isLinux ? LinuxSystemMonitor() : const UnsupportedSystemMonitor();

/// Default factory; tests override with a fake or unsupported port.
SystemMonitorPort Function() createSystemMonitorPort = platformSystemMonitor;

final systemMonitorPortProvider = Provider<SystemMonitorPort>(
  (_) => createSystemMonitorPort(),
);

/// Polls system telemetry once per second ONLY while mounted (i.e. while the
/// Quick Menu Performance tab is open).
final systemMonitorProvider =
    NotifierProvider.autoDispose<SystemMonitorNotifier, SystemTelemetry?>(
      SystemMonitorNotifier.new,
    );

class SystemMonitorNotifier extends Notifier<SystemTelemetry?> {
  static const period = Duration(seconds: 1);

  @override
  SystemTelemetry? build() {
    final port = ref.watch(systemMonitorPortProvider);
    port.reset();
    var reading = false;
    Future<void> sample() async {
      if (reading) return;
      reading = true;
      try {
        final next = await port.read();
        if (!ref.mounted) return;
        state = next;
      } finally {
        reading = false;
      }
    }

    scheduleMicrotask(() {
      if (ref.mounted) unawaited(sample());
    });
    final timer = Timer.periodic(period, (_) => unawaited(sample()));
    ref.onDispose(() {
      timer.cancel();
      port.reset();
    });
    return null;
  }
}
