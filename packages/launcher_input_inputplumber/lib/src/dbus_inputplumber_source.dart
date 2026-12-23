// Vraie source D-Bus (bus système). Jamais construite par les tests : un
// socket AF_UNIX réel plante Windows. Voir AGENTS.md.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';

const _service = 'org.shadowblip.InputPlumber';
const _defaultComposite = '/org/shadowblip/InputPlumber/CompositeDevice0';
const _fallbackTarget = '/org/shadowblip/InputPlumber/devices/target/dbus0';
const _compositeIface = 'org.shadowblip.Input.CompositeDevice';
const _targetIface = 'org.shadowblip.Input.DBusDevice';
const _virtualIface = 'org.shadowblip.Input.Target';
const _root = '/org/shadowblip/InputPlumber';
const _properties = 'org.freedesktop.DBus.Properties';
const _objectManager = 'org.freedesktop.DBus.ObjectManager';
const _timeout = Duration(seconds: 3);
final _compositePattern = RegExp('^$_root/CompositeDevice[0-9]+\$');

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
      : _preferredPath = compositePath,
        _compositePath = compositePath;

  final String _preferredPath;
  String _compositePath;
  DBusClient? _client;
  DBusRemoteObject? _composite;
  final _events = StreamController<InputPlumberEvent>.broadcast();
  StreamSubscription<DBusSignal>? _signals;
  late final _link = StreamController<InputPlumberLink>.broadcast(
    onListen: _follow,
    onCancel: _unfollow,
  );
  final _linkSignals = <StreamSubscription<Object>>[];

  DBusRemoteObject get _obj => _composite ??= DBusRemoteObject(
        _client ??= DBusClient.system(),
        name: _service,
        path: DBusObjectPath(_compositePath),
      );

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      // Un service qui redémarre ne doit pas bloquer les écritures suivantes.
      return await call().timeout(_timeout);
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
  Future<List<String>?> readTargetDevices() async {
    try {
      return await _guard(() async {
        final v = await _obj.getProperty(_compositeIface, 'TargetDevices');
        final types = <String>[];
        for (final path in v.asArray()) {
          final type = await DBusRemoteObject(
            _client ??= DBusClient.system(),
            name: _service,
            path: DBusObjectPath(_pathOf(path)),
          ).getProperty(_virtualIface, 'DeviceType');
          types.add(type.asString());
        }
        return types;
      });
    } on InputPlumberException {
      return null;
    }
  }

  @override
  Future<String?> readProfilePath() async {
    try {
      return await _guard(() async {
        final v = await _obj.getProperty(_compositeIface, 'ProfilePath');
        final path = v.asString();
        return path.isEmpty ? null : path;
      });
    } on InputPlumberException {
      return null;
    }
  }

  @override
  Future<String?> readProfileYaml() async {
    try {
      return await _guard(() async {
        final response = await _obj.callMethod(
          _compositeIface,
          'GetProfileYaml',
          const [],
          replySignature: DBusSignature('s'),
        );
        final yaml = response.returnValues.first.asString();
        return yaml.isEmpty ? null : yaml;
      });
    } on InputPlumberException {
      return null;
    }
  }

  @override
  Future<void> loadProfileFromYaml(String yaml) => _guard(() async {
        await _obj.callMethod(
          _compositeIface,
          'LoadProfileFromYaml',
          [DBusString(yaml)],
          replySignature: DBusSignature(''),
        );
      });

  @override
  Future<void> loadProfilePath(String path) => _guard(() async {
        await _obj.callMethod(
          _compositeIface,
          'LoadProfilePath',
          [DBusString(path)],
          replySignature: DBusSignature(''),
        );
      });

  static String _pathOf(DBusValue v) =>
      v is DBusObjectPath ? v.value : v.asString();

  @override
  Stream<InputPlumberLink> get link => _link.stream;

  void _follow() {
    final client = _client ??= DBusClient.system();
    Stream<DBusSignal> signals(String interface) => DBusSignalStream(
          client,
          sender: _service,
          interface: interface,
          pathNamespace: DBusObjectPath(_root),
        );
    _linkSignals
      ..add(client.nameOwnerChanged.where((e) => e.name == _service).listen(
            (e) => _link.add(e.newOwner == null
                ? InputPlumberLink.lost
                : InputPlumberLink.returned),
            onError: _link.addError,
          ))
      ..add(signals(_objectManager).listen(_onObject, onError: _link.addError))
      ..add(
          signals(_properties).listen(_onProperties, onError: _link.addError));
  }

  /// `InterfacesAdded` / `InterfacesRemoved` d'une manette composite.
  void _onObject(DBusSignal signal) {
    if (signal.values.isEmpty || signal.values[0] is! DBusObjectPath) return;
    final path = _pathOf(signal.values[0]);
    if (!_compositePattern.hasMatch(path)) return;
    // Une autre manette qui se branche ne fait pas reposer les réglages.
    final ours = path == _compositePath;
    if (signal.name == 'InterfacesAdded') {
      _link.add(ours ? InputPlumberLink.returned : InputPlumberLink.changed);
    } else if (signal.name == 'InterfacesRemoved' && ours) {
      _link.add(InputPlumberLink.lost);
    }
  }

  void _onProperties(DBusSignal signal) {
    if (signal.path.value != _compositePath || signal.values.length < 3) return;
    if (signal.values[0].asString() != _compositeIface) return;
    if (signal.values[1].asStringVariantDict().containsKey(
              'SourceDevicePaths',
            ) ||
        signal.values[2].asStringArray().contains('SourceDevicePaths')) {
      _link.add(InputPlumberLink.changed);
    }
  }

  Future<void> _unfollow() async {
    final signals = [..._linkSignals];
    _linkSignals.clear();
    for (final signal in signals) {
      await signal.cancel();
    }
  }

  @override
  Future<void> refresh() => _guard(() async {
        _compositePath = await _findComposite();
        _composite = null;
        final old = _signals;
        if (old == null || _events.isClosed) return;
        // Remplacé sans attendre : deux appels ne doublent pas l'abonnement.
        final cancelled = old.cancel();
        _signals = _openSignals();
        await cancelled;
      });

  /// La manette habituelle, sinon la première annoncée.
  Future<String> _findComposite() async {
    final objects = await DBusRemoteObjectManager(
      _client ??= DBusClient.system(),
      name: _service,
      path: DBusObjectPath(_root),
    ).getManagedObjects().then(
          (o) => o.keys.map((p) => p.value).where(_compositePattern.hasMatch),
          onError: (Object _) => const <String>[],
        );
    final found = objects.toList()..sort();
    if (found.isEmpty || found.contains(_preferredPath)) return _preferredPath;
    return found.first;
  }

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
    await _unfollow();
    await _events.close();
    await _link.close();
    await _client?.close();
  }
}
