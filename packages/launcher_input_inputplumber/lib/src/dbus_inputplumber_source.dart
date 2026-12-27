// Vraie source D-Bus (bus système). Jamais construite par les tests : un
// socket AF_UNIX réel plante Windows. Voir AGENTS.md.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_input_inputplumber/src/composite_device_selection.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';
import 'package:logging/logging.dart';

final _log = Logger('input');

const _service = 'org.shadowblip.InputPlumber';
const _defaultComposite = defaultCompositeDevicePath;
const _fallbackTarget = '/org/shadowblip/InputPlumber/devices/target/dbus0';
const _compositeIface = compositeDeviceInterface;
const _targetIface = 'org.shadowblip.Input.DBusDevice';
const _virtualIface = 'org.shadowblip.Input.Target';
const _root = '/org/shadowblip/InputPlumber';
const _targetNamespace = '$_root/devices/target';
const _properties = 'org.freedesktop.DBus.Properties';
const _objectManager = 'org.freedesktop.DBus.ObjectManager';
const _timeout = Duration(seconds: 3);

/// Tight timeout for latency-sensitive intercept mode switches (overlay open /
/// close): a local D-Bus property write completes in a few ms, and a slow call
/// must never wedge the mode queue past the 2 s isolation budget.
const _fastTimeout = Duration(milliseconds: 700);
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
  bool _resolved = false;
  String _activeTargetPath = _fallbackTarget;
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

  Future<DBusRemoteObject> _resolveObj() async {
    if (!_resolved) {
      _compositePath = await _findComposite();
      _composite = null;
      _resolved = true;
    }
    return _obj;
  }

  Future<T> _guard<T>(
    Future<T> Function() call, {
    Duration timeout = _timeout,
  }) async {
    try {
      // Un service qui redémarre ne doit pas bloquer les écritures suivantes.
      return await call().timeout(timeout);
    } on DBusMethodResponseException catch (e) {
      throw InputPlumberException('${e.errorName}: ${e.response.values}');
    } on Object catch (e) {
      throw InputPlumberException('$e');
    }
  }

  @override
  Future<String?> deviceName() => _guard(() async {
        final obj = await _resolveObj();
        final v = await obj.getProperty(_compositeIface, 'Name');
        return v.asString();
      });

  @override
  Future<int> readInterceptMode() => _guard(
        () async {
          final obj = await _resolveObj();
          final v = await obj.getProperty(_compositeIface, 'InterceptMode');
          return v.asUint32();
        },
        timeout: _fastTimeout,
      );

  @override
  Future<void> setInterceptMode(int mode) => _guard(
        () async {
          final obj = await _resolveObj();
          await obj.setProperty(
              _compositeIface, 'InterceptMode', DBusUint32(mode));
        },
        timeout: _fastTimeout,
      );

  @override
  Future<void> setInterceptActivation(InterceptActivation activation) => _guard(
        () async {
          final obj = await _resolveObj();
          await obj.callMethod(
            _compositeIface,
            'SetInterceptActivation',
            [
              DBusArray.string(activation.buttons),
              DBusString(activation.target),
            ],
            replySignature: DBusSignature(''),
          );
        },
        timeout: _fastTimeout,
      );

  @override
  Future<void> setTargetDevices(List<String> types) => _guard(() async {
        final obj = await _resolveObj();
        await obj.callMethod(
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
        final obj = await _resolveObj();
        final v = await obj.getProperty(_compositeIface, 'TargetDevices');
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
        final obj = await _resolveObj();
        final v = await obj.getProperty(_compositeIface, 'ProfilePath');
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
        final obj = await _resolveObj();
        final response = await obj.callMethod(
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
        final obj = await _resolveObj();
        await obj.callMethod(
          _compositeIface,
          'LoadProfileFromYaml',
          [DBusString(yaml)],
          replySignature: DBusSignature(''),
        );
      });

  @override
  Future<void> loadProfilePath(String path) => _guard(() async {
        final obj = await _resolveObj();
        await obj.callMethod(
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
    final linkEvent = classifyCompositeObjectSignal(
      signalName: signal.name,
      objectPath: path,
      currentCompositePath: _compositePath,
      interfaces: _signalInterfaces(signal),
    );
    if (linkEvent != null) _link.add(linkEvent);
  }

  static Set<String>? _signalInterfaces(DBusSignal signal) {
    if (signal.values.length < 2) return null;
    try {
      if (signal.name == 'InterfacesRemoved') {
        return signal.values[1].asStringArray().toSet();
      }
      if (signal.name == 'InterfacesAdded') {
        return {
          for (final key in signal.values[1].asDict().keys) key.asString(),
        };
      }
    } on Object {
      // Charge utile inattendue : repli conservateur.
    }
    return null;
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
        _resolved = true;
        final target = await _targetPath();
        if (target != _activeTargetPath) {
          _activeTargetPath = target;
          _log.info(
            'InputPlumber target updated: composite=$_compositePath target=$target',
          );
        }
        if (_signals == null && !_events.isClosed) {
          _signals = _openSignals();
        }
      });

  /// La manette principale (hors périphériques auxiliaires comme `CEC Remote`).
  Future<String> _findComposite() async {
    final objects = await DBusRemoteObjectManager(
      _client ??= DBusClient.system(),
      name: _service,
      path: DBusObjectPath(_root),
    ).getManagedObjects().then(
          (o) => o,
          onError: (Object _) =>
              const <DBusObjectPath, Map<String, Map<String, DBusValue>>>{},
        );
    final composites = <String, String?>{};
    for (final entry in objects.entries) {
      final path = entry.key.value;
      if (!_compositePattern.hasMatch(path)) continue;
      final rawName = entry.value[_compositeIface]?['Name'];
      final name = rawName is DBusString ? rawName.value : null;
      composites[path] = name;
    }
    final selected = selectCompositeDevicePath(
      composites,
      preferredPath: _preferredPath,
    );
    if (selected != _preferredPath && composites.containsKey(_preferredPath)) {
      _log.info(
        'InputPlumber selected $selected (${composites[selected]}) '
        'over $_preferredPath (${composites[_preferredPath]})',
      );
    }
    return selected;
  }

  @override
  Stream<InputPlumberEvent> get events {
    if (_signals == null && !_events.isClosed) {
      _signals = _openSignals();
      unawaited(
        _targetPath().then((path) {
          _activeTargetPath = path;
          _log.info(
            'InputPlumber listening: composite=$_compositePath target=$path',
          );
        }),
      );
    }
    return _events.stream;
  }

  /// Un seul abonnement stable sur le namespace des cibles D-Bus : évite les
  /// cycles RemoveMatch/AddMatch et les courses lors des reconnexions USB.
  StreamSubscription<DBusSignal> _openSignals() {
    final stream = DBusSignalStream(
      _client ??= DBusClient.system(),
      sender: _service,
      pathNamespace: DBusObjectPath(_targetNamespace),
      interface: _targetIface,
      name: 'InputEvent',
    );
    return stream.listen(
      (signal) {
        if (signal.path.value != _activeTargetPath) return;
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
      final obj = await _resolveObj();
      final v = await obj.getProperty(_compositeIface, 'DbusDevices');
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
