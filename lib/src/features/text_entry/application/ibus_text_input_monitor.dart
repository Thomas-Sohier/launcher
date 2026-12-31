// IBus Panel D-Bus monitor for automatic virtual keyboard popup under
// Gamescope.
//
// Connects to the running ibus-daemon private D-Bus socket, registers
// `/org/freedesktop/IBus/Panel` (`org.freedesktop.IBus.Panel`), and claims the
// `org.freedesktop.IBus.Panel` bus name so GTK/Qt/Flutter apps report
// `FocusIn` / `FocusOut` events whenever a text field gains or loses focus.
// Fails soft on any error so it never crashes or blocks the launcher.

import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/text_entry/application/text_input_focus_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

const _panelBusName = 'org.freedesktop.IBus.Panel';
const _panelObjectPath = '/org/freedesktop/IBus/Panel';
const _panelInterface = 'org.freedesktop.IBus.Panel';

/// Parses the `IBUS_ADDRESS=...` assignment from an IBus bus file
/// (`~/.config/ibus/bus/*-unix-*`). Returns `null` when absent or empty.
@visibleForTesting
String? parseIbusAddress(String content) {
  for (final rawLine in content.split('\n')) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('export ')) {
      line = line.substring('export '.length).trim();
    }
    const prefix = 'IBUS_ADDRESS=';
    if (!line.startsWith(prefix)) continue;
    var value = line.substring(prefix.length).trim();
    if (value.length >= 2 &&
        ((value.startsWith("'") && value.endsWith("'")) ||
            (value.startsWith('"') && value.endsWith('"')))) {
      value = value.substring(1, value.length - 1).trim();
    }
    if (value.isEmpty || value == '(null)') return null;
    return value;
  }
  return null;
}

/// Derives the IBus bus file suffix for the current display environment
/// (e.g. `:0` / `:0.0` -> `-unix-0`, `wayland-0` -> `-unix-wayland-0`).
@visibleForTesting
String? ibusDisplaySuffix(Map<String, String> environment) {
  final display = environment['DISPLAY']?.trim();
  if (display != null && display.isNotEmpty) {
    if (display.startsWith(':')) {
      final number = display.substring(1).split('.').first;
      if (number.isNotEmpty) return '-unix-$number';
    } else {
      return '-unix-$display';
    }
  }
  final wayland = environment['WAYLAND_DISPLAY']?.trim();
  if (wayland != null && wayland.isNotEmpty) {
    return '-unix-$wayland';
  }
  return null;
}

/// Linux [TextInputFocusPort] backed by `org.freedesktop.IBus.Panel`.
class IbusTextInputMonitor implements TextInputFocusPort {
  IbusTextInputMonitor({Map<String, String>? environment})
    : _environment = environment ?? Platform.environment {
    _controller = StreamController<bool>.broadcast(onListen: _ensureStarted);
  }

  final Map<String, String> _environment;
  late final StreamController<bool> _controller;

  DBusClient? _client;
  bool _started = false;
  bool _closed = false;

  @override
  Stream<bool> get focusChanges => _controller.stream;

  void _ensureStarted() {
    if (_started || _closed || !Platform.isLinux) return;
    _started = true;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      final address = await _discoverAddress();
      if (_closed || address == null) return;

      final client = DBusClient(DBusAddress(address));
      _client = client;

      final panel = _IbusPanelObject(
        onFocusChanged: ({required bool focused}) {
          if (!_closed && !_controller.isClosed) {
            _controller.add(focused);
          }
        },
      );
      await client.registerObject(panel);
      if (_closed) {
        await _closeClient();
        return;
      }

      final reply = await client.requestName(
        _panelBusName,
        flags: const {DBusRequestNameFlag.doNotQueue},
      );
      if (_closed ||
          (reply != DBusRequestNameReply.primaryOwner &&
              reply != DBusRequestNameReply.alreadyOwner)) {
        Log.input.fine('ibus panel name not acquired ($reply); staying idle');
        await _closeClient();
        return;
      }

      Log.input.info('ibus panel registered on $address');
    } on Object catch (e) {
      Log.input.fine('ibus text input monitor unavailable: $e');
      await _closeClient();
    }
  }

  Future<String?> _discoverAddress() async {
    final fromCli = await _discoverAddressFromCli();
    if (fromCli != null) return fromCli;
    return _discoverAddressFromBusFiles();
  }

  Future<String?> _discoverAddressFromCli() async {
    Process? process;
    try {
      process = await Process.start('ibus', const [
        'address',
      ], environment: _environment);
      final stdoutFuture = process.stdout
          .transform(const SystemEncoding().decoder)
          .join()
          .catchError((Object _) => '');
      final stderrFuture = process.stderr
          .drain<void>()
          .then<void>((_) {})
          .catchError((Object _) {});
      final (exitCode, stdoutText, _) = await (
        process.exitCode,
        stdoutFuture,
        stderrFuture,
      ).wait.timeout(const Duration(seconds: 2));
      if (exitCode != 0) return null;
      final out = stdoutText.trim();
      if (out.isEmpty || out == '(null)') return null;
      return out;
    } on Object {
      process?.kill();
      return null;
    }
  }

  Future<String?> _discoverAddressFromBusFiles() async {
    try {
      final configHome = _environment['XDG_CONFIG_HOME'];
      final home = _environment['HOME'];
      final base = (configHome != null && configHome.isNotEmpty)
          ? configHome
          : (home != null && home.isNotEmpty)
          ? p.join(home, '.config')
          : null;
      if (base == null) return null;

      final dir = Directory(p.join(base, 'ibus', 'bus'));
      if (!await dir.exists()) return null;

      final candidates = <File>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.')) continue;
        candidates.add(entity);
      }
      if (candidates.isEmpty) return null;

      // Prioritize the bus file matching the current DISPLAY, then most recent.
      final preferredSuffix = ibusDisplaySuffix(_environment);
      final withMeta = <(File, bool, DateTime)>[];
      for (final file in candidates) {
        final stat = await file.stat();
        final matches =
            preferredSuffix != null && file.path.endsWith(preferredSuffix);
        withMeta.add((file, matches, stat.modified));
      }
      withMeta.sort((a, b) {
        if (a.$2 != b.$2) return a.$2 ? -1 : 1;
        return b.$3.compareTo(a.$3);
      });

      for (final (file, _, _) in withMeta) {
        final address = parseIbusAddress(await file.readAsString());
        if (address != null) return address;
      }
      return null;
    } on Object {
      return null;
    }
  }

  Future<void> _closeClient() async {
    final client = _client;
    _client = null;
    if (client == null) return;
    try {
      await client.close();
    } on Object {
      // Fail soft on shutdown.
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _closeClient();
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}

class _IbusPanelObject extends DBusObject {
  _IbusPanelObject({required this.onFocusChanged})
    : super(DBusObjectPath(_panelObjectPath));

  final void Function({required bool focused}) onFocusChanged;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface != null &&
        methodCall.interface != _panelInterface) {
      return super.handleMethodCall(methodCall);
    }
    switch (methodCall.name) {
      case 'FocusIn' || 'FocusInId':
        onFocusChanged(focused: true);
        return DBusMethodSuccessResponse();
      case 'FocusOut' || 'FocusOutId':
        onFocusChanged(focused: false);
        return DBusMethodSuccessResponse();
      case 'SetCursorLocation' ||
          'SetCursorLocationRelative' ||
          'UpdateProperty' ||
          'RegisterProperties' ||
          'StateChanged' ||
          'Reset' ||
          'HidePreeditText' ||
          'HideAuxiliaryText' ||
          'HideLookupTable' ||
          'ShowPreeditText' ||
          'ShowAuxiliaryText' ||
          'ShowLookupTable' ||
          'UpdatePreeditText' ||
          'UpdateAuxiliaryText' ||
          'UpdateLookupTable' ||
          'PageUpLookupTable' ||
          'PageDownLookupTable' ||
          'CursorUpLookupTable' ||
          'CursorDownLookupTable' ||
          'Destroy':
        return DBusMethodSuccessResponse();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }
}
