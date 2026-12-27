// Vraie source D-Bus (bus système). Jamais construite par les tests : un
// socket AF_UNIX réel plante Windows. Voir AGENTS.md.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_input_inputplumber/src/composite_device_selection.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_filter_source.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';

const _service = 'org.shadowblip.InputPlumber';
const _root = '/org/shadowblip/InputPlumber';
const _iface = compositeDeviceInterface;
const _properties = 'org.freedesktop.DBus.Properties';
const _timeout = Duration(seconds: 1);
final _compositePattern = RegExp('^$_root/CompositeDevice[0-9]+\$');

class DBusInputPlumberFilterSource implements InputPlumberFilterSource {
  DBusInputPlumberFilterSource({
    String compositePath = defaultCompositeDevicePath,
  })  : _preferredPath = compositePath,
        _compositePath = compositePath;

  final String _preferredPath;
  String _compositePath;
  bool _resolved = false;
  late final DBusClient _client = _open();
  DBusRemoteObject? _object;
  late final StreamController<void> _resets = StreamController.broadcast(
    onListen: _follow,
    onCancel: _unfollow,
  );
  final _signals = <StreamSubscription<void>>[];
  bool _opened = false;

  DBusClient _open() {
    _opened = true;
    return DBusClient.system();
  }

  Future<DBusRemoteObject> _resolveObject() async {
    if (!_resolved) {
      _compositePath = await _findComposite();
      _object = null;
      _resolved = true;
    }
    return _object ??= DBusRemoteObject(
      _client,
      name: _service,
      path: DBusObjectPath(_compositePath),
    );
  }

  Future<String> _findComposite() async {
    final objects = await DBusRemoteObjectManager(
      _client,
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
      final rawName = entry.value[_iface]?['Name'];
      final name = rawName is DBusString ? rawName.value : null;
      composites[path] = name;
    }
    return selectCompositeDevicePath(
      composites,
      preferredPath: _preferredPath,
    );
  }

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } on DBusMethodResponseException catch (e) {
      throw InputPlumberException('${e.errorName}: ${e.response.values}');
    } on Object catch (e) {
      throw InputPlumberException('$e');
    }
  }

  Future<Map<String, List<String>>> _read(String property) => _guard(() async {
        final object = await _resolveObject();
        final value = await object.getProperty(_iface, property);
        return {
          for (final MapEntry(:key, :value) in value.asDict().entries)
            key.asString(): value.asStringArray().toList(),
        };
      });

  @override
  Future<Map<String, List<String>>> filterableEvents() =>
      _read('FilterableEvents');

  @override
  Future<Map<String, List<String>>> filteredEvents() => _read('FilteredEvents');

  @override
  Future<void> setFilteredEvents(Map<String, List<String>> events) =>
      _guard(() async {
        final object = await _resolveObject();
        await object.setProperty(
          _iface,
          'FilteredEvents',
          DBusDict(DBusSignature('s'), DBusSignature('as'), {
            for (final MapEntry(:key, :value) in events.entries)
              DBusString(key): DBusArray.string(value),
          }),
        );
      });

  @override
  Stream<void> get resets => _resets.stream;

  void _follow() {
    _signals
      ..add(_client.nameOwnerChanged
          .where((e) => e.name == _service && e.newOwner != null)
          .listen(
        (_) {
          _resolved = false;
          _object = null;
          _resets.add(null);
        },
        onError: _resets.addError,
      ))
      ..add(DBusSignalStream(
        _client,
        sender: _service,
        interface: _properties,
        pathNamespace: DBusObjectPath(_root),
      ).listen(_onProperties, onError: _resets.addError));
  }

  void _onProperties(DBusSignal signal) {
    if (signal.path.value != _compositePath || signal.values.length < 3) return;
    if (signal.values[0].asString() != _iface) return;
    if (signal.values[1].asStringVariantDict().containsKey(
              'SourceDevicePaths',
            ) ||
        signal.values[2].asStringArray().contains('SourceDevicePaths')) {
      _resets.add(null);
    }
  }

  Future<void> _unfollow() async {
    final signals = [..._signals];
    _signals.clear();
    for (final signal in signals) {
      await signal.cancel();
    }
  }

  @override
  Future<void> close() async {
    await _unfollow();
    await _resets.close();
    if (_opened) await _client.close();
  }
}
