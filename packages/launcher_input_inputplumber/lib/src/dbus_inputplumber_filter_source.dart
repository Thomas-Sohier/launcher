// Vraie source D-Bus (bus système). Jamais construite par les tests : un
// socket AF_UNIX réel plante Windows. Voir AGENTS.md.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_filter_source.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';

const _service = 'org.shadowblip.InputPlumber';
const _composite = '/org/shadowblip/InputPlumber/CompositeDevice0';
const _iface = 'org.shadowblip.Input.CompositeDevice';
const _timeout = Duration(seconds: 3);

class DBusInputPlumberFilterSource implements InputPlumberFilterSource {
  late final DBusClient _client = _open();
  late final DBusRemoteObject _object = DBusRemoteObject(
    _client,
    name: _service,
    path: DBusObjectPath(_composite),
  );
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
        final value = await _object.getProperty(_iface, property);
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
      _guard(() => _object.setProperty(
            _iface,
            'FilteredEvents',
            DBusDict(DBusSignature('s'), DBusSignature('as'), {
              for (final MapEntry(:key, :value) in events.entries)
                DBusString(key): DBusArray.string(value),
            }),
          ));

  @override
  Stream<void> get resets => _resets.stream;

  void _follow() {
    _signals
      ..add(_client.nameOwnerChanged
          .where((e) => e.name == _service && e.newOwner != null)
          .listen((_) => _resets.add(null), onError: _resets.addError))
      ..add(_object.propertiesChanged
          .where((e) =>
              e.propertiesInterface == _iface &&
              (e.changedProperties.containsKey('SourceDevicePaths') ||
                  e.invalidatedProperties.contains('SourceDevicePaths')))
          .listen((_) => _resets.add(null), onError: _resets.addError));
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
