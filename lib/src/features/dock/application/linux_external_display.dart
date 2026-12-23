// Linux DRM sysfs implementation of [ExternalDisplayPort].
//
// Polls `/sys/class/drm` (or an injected directory in tests) for `card*-*`
// connectors excluding `eDP-*` (internal panel) and `Writeback-*` (virtual),
// and checks whether their `status` file trims to `connected`.

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/dock/application/external_display_port.dart';

class LinuxExternalDisplay implements ExternalDisplayPort {
  LinuxExternalDisplay({
    String drmPath = '/sys/class/drm',
    Duration pollInterval = const Duration(seconds: 3),
  }) : _drmPath = drmPath,
       _pollInterval = pollInterval {
    _controller = StreamController<bool>.broadcast(
      onListen: _startPolling,
      onCancel: _stopPolling,
    );
  }

  static final RegExp _connectorPattern = RegExp(r'^card[^-]+-(.+)$');

  final String _drmPath;
  final Duration _pollInterval;

  late final StreamController<bool> _controller;
  Timer? _timer;
  bool? _lastConnected;
  bool _disposed = false;
  bool _polling = false;

  @override
  Future<bool> isExternalConnected() async {
    final dir = Directory(_drmPath);
    final List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } on FileSystemException {
      return false;
    }

    for (final entry in entries) {
      final name = p.basename(entry.path);
      final match = _connectorPattern.firstMatch(name);
      if (match == null) continue;
      final connector = match.group(1)!;
      if (connector.startsWith('eDP-') || connector.startsWith('Writeback-')) {
        continue;
      }
      final statusFile = File(p.join(entry.path, 'status'));
      try {
        final status = (await statusFile.readAsString()).trim();
        if (status == 'connected') return true;
      } on FileSystemException {
        continue;
      }
    }
    return false;
  }

  @override
  Stream<bool> watchExternalConnected() => _controller.stream;

  void _startPolling() {
    if (_disposed || _timer != null) return;
    unawaited(_poll());
    _timer = Timer.periodic(_pollInterval, (_) => unawaited(_poll()));
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _poll() async {
    if (_disposed || _polling) return;
    _polling = true;
    try {
      final connected = await isExternalConnected();
      if (_disposed || _controller.isClosed) return;
      if (_lastConnected != connected) {
        _lastConnected = connected;
        _controller.add(connected);
      }
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopPolling();
    unawaited(_controller.close());
  }
}
