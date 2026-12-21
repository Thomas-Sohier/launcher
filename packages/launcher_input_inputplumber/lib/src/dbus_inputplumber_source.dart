// Vraie source D-Bus (bus système). Jamais construite par les tests : un
// socket AF_UNIX réel plante Windows. Voir AGENTS.md.

import 'dart:async';

import 'package:dbus/dbus.dart';

import 'inputplumber_source.dart';

const _service = 'org.shadowblip.InputPlumber';
const _defaultComposite = '/org/shadowblip/InputPlumber/CompositeDevice0';
const _fallbackTarget = '/org/shadowblip/InputPlumber/devices/target/dbus0';
const _compositeIface = 'org.shadowblip.Input.CompositeDevice';
const _targetIface = 'org.shadowblip.Input.DBusDevice';

/// Sonde : InputPlumber est-il présent sur le bus système ? Faux en cas
/// d'erreur (pas de bus, pas Linux).
Future<bool> probeInputPlumber() async {
  final client = DBusClient.system();
  try {
    return (await client.listNames()).contains(_service);
  } on Object {
    return false;
  } finally {
    await client.close();
  }
}

class DBusInputPlumberSource implements InputPlumberSource {
  DBusInputPlumberSource({String compositePath = _defaultComposite})
      : _compositePath = compositePath;

  final String _compositePath;
  DBusClient? _client;
  DBusRemoteObject? _composite;
  final _events = StreamController<InputPlumberEvent>.broadcast();
  StreamSubscription<DBusSignal>? _signals;

  DBusRemoteObject get _obj => _composite ??= DBusRemoteObject(
        _client ??= DBusClient.system(),
        name: _service,
        path: DBusObjectPath(_compositePath),
      );

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DBusMethodResponseException catch (e) {
      throw InputPlumberException('${e.errorName}: ${e.response.values}');
    } on Object catch (e) {
      throw InputPlumberException('$e');
    }
  }

  @override
  Future<String?> deviceName() => _guard(() async {
        final v = await _obj.getProperty(_compositeIface, 'Name');
        return v.asString();
      });

  @override
  Future<int> readInterceptMode() => _guard(() async {
        final v = await _obj.getProperty(_compositeIface, 'InterceptMode');
        return v.asUint32();
      });

  @override
  Future<void> setInterceptMode(int mode) => _guard(() async {
        await _obj.setProperty(
            _compositeIface, 'InterceptMode', DBusUint32(mode));
      });

  @override
  Future<void> setInterceptActivation(InterceptActivation activation) =>
      _guard(() async {
        await _obj.callMethod(
          _compositeIface,
          'SetInterceptActivation',
          [
            DBusArray.string(activation.buttons),
            DBusString(activation.target),
          ],
          replySignature: DBusSignature(''),
        );
      });

  @override
  Future<void> setTargetDevices(List<String> types) => _guard(() async {
        await _obj.callMethod(
          _compositeIface,
          'SetTargetDevices',
          [DBusArray.string(types)],
          replySignature: DBusSignature(''),
        );
      });

  @override
  Stream<InputPlumberEvent> get events {
    _signals ??= _openSignals();
    return _events.stream;
  }

  StreamSubscription<DBusSignal> _openSignals() {
    final stream = _targetPath().asStream().asyncExpand(
          (path) => DBusRemoteObjectSignalStream(
            object: DBusRemoteObject(
              _client ??= DBusClient.system(),
              name: _service,
              path: DBusObjectPath(path),
            ),
            interface: _targetIface,
            name: 'InputEvent',
          ),
        );
    return stream.listen(
      (signal) {
        if (signal.values.length < 2) return;
        _events.add(
          InputPlumberEvent(
            signal.values[0].asString(),
            signal.values[1].asDouble(),
          ),
        );
      },
      onError: _events.addError,
    );
  }

  Future<String> _targetPath() async {
    try {
      final v = await _obj.getProperty(_compositeIface, 'DbusDevices');
      final paths = v.asArray().map(
            (e) => e is DBusObjectPath ? e.value : e.asString(),
          );
      if (paths.isNotEmpty) return paths.first;
    } on Object {
      // Repli sur le chemin habituel.
    }
    return _fallbackTarget;
  }

  @override
  Future<void> close() async {
    await _signals?.cancel();
    await _events.close();
    await _client?.close();
  }
}
