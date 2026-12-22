// Touches lues sans grab : un isolate ouvre les nœuds evdev dont le nom
// correspond à une règle et traduit leurs EV_KEY en NavEvent. Les autres
// lecteurs (compositeur, jeu) reçoivent toujours ces touches.
//
// L'isolate dort tant qu'aucune de ces touches ne bouge : le noyau filtre le
// reste (sticks et gâchettes d'une manette en jeu, autres touches).

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/input_hotplug.dart';
import 'package:launcher_linux_ffi/evdev.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';

/// Les périphériques dont le nom correspond à l'expression [name] traduisent
/// [keys] (code EV_KEY → touche).
class PassiveKeyRule {
  const PassiveKeyRule(this.name, this.keys);
  final String name;
  final Map<int, NavKey> keys;
}

const int keyVolumeDown = 114;
const int keyVolumeUp = 115;
const int keyPower = 116;

class EvdevPassiveKeySource implements PassiveKeySource {
  EvdevPassiveKeySource(this.rules);

  final List<PassiveKeyRule> rules;
  final _events = StreamController<NavEvent>.broadcast();
  WakeSignal? _stop;
  bool _started = false;

  @override
  Stream<NavEvent> get events {
    if (!_started) {
      _started = true;
      unawaited(_spawn());
    }
    return _events.stream;
  }

  Future<void> _spawn() async {
    final inbox = ReceivePort();
    WakeSignal? stop;
    // L'isolate envoie [touche, appui], puis `null` (onExit) à son arrêt :
    // plus personne n'attend alors sur le signal.
    void finish() {
      inbox.close();
      _stop = null;
      stop?.close();
    }

    inbox.listen((message) {
      switch (message) {
        case [final int key, final int value] when !_events.isClosed:
          _events.add(NavEvent(NavKey.values[key], pressed: value == 1));
        case null:
          finish();
      }
    });
    final table = <(String, Map<int, int>)>[
      for (final r in rules)
        (r.name, {for (final e in r.keys.entries) e.key: e.value.index}),
    ];
    try {
      stop = _stop = WakeSignal();
      await Isolate.spawn(
        _main,
        (inbox.sendPort, table, stop.fd),
        onExit: inbox.sendPort,
        debugName: 'evdev-passive-keys',
      );
    } on Object catch (e) {
      finish();
      if (!_events.isClosed) _events.addError(e);
    }
  }

  @override
  Future<void> close() async {
    _stop?.signal();
    await _events.close();
  }
}

void _main((SendPort, List<(String, Map<int, int>)>, int) args) {
  final (out, raw, stopFd) = args;
  final reader = _PassiveReader(
    [for (final (name, keys) in raw) (RegExp(name), keys)],
    (key, value) => out.send([key, value]),
  );
  try {
    reader.run(stopFd);
  } finally {
    reader.close();
  }
}

class _PassiveReader {
  _PassiveReader(this._rules, this._onKey);

  final List<(RegExp, Map<int, int>)> _rules;
  final void Function(int key, int value) _onKey;

  final _open = <String, (EvdevDevice, Map<int, int>)>{};
  final _poller = FdPoller();
  final _hotplug = InputHotplug();

  void run(int stopFd) {
    _scan();
    while (true) {
      final ready = _poller.wait([
        stopFd,
        if (_hotplug.fd case final fd?) fd,
        for (final (device, _) in _open.values) device.fd,
      ], timeout: _hotplug.untilDue);
      if (ready.readable.contains(stopFd)) return;
      if (ready.readable.contains(_hotplug.fd)) _hotplug.changed();
      for (final (device, keys) in _open.values.toList()) {
        if (ready.readable.contains(device.fd)) _forward(device, keys);
        // Débranché : poll() le signalerait sans fin.
        if (ready.failed.contains(device.fd)) _drop(device);
      }
      if (_hotplug.isDue) _scan();
    }
  }

  void _forward(EvdevDevice device, Map<int, int> keys) {
    for (final e in device.drainAvailable()) {
      final key = keys[e.code];
      // Appui ou relâchement : les répétitions sont ignorées.
      if (e.isKey && key != null && !e.isRepeat) _onKey(key, e.value);
    }
  }

  void _drop(EvdevDevice device) {
    _open.remove(device.path);
    device.close();
  }

  void _scan() {
    _hotplug.rearm();
    final Iterable<FileSystemEntity> nodes;
    try {
      nodes = Directory('/sys/class/input').listSync();
    } on FileSystemException {
      return;
    }
    for (final node in nodes) {
      final id = node.path.split('/').last;
      final path = '/dev/input/$id';
      if (!id.startsWith('event') || _open.containsKey(path)) continue;
      final keys = _keysFor(node.path);
      if (keys == null) continue;
      try {
        final device = EvdevDevice.open(path);
        _open[path] = (device, keys);
        device.listenOnlyToKeys(keys.keys);
      } on FileSystemException {
        // Pas (encore) le droit de lire ce nœud : le changement de droits
        // provoquera une nouvelle lecture.
      }
    }
  }

  /// Touches à traduire pour ce périphérique, null si aucune règle ne le vise.
  Map<int, int>? _keysFor(String sysPath) {
    final String name;
    try {
      name = File('$sysPath/device/name').readAsStringSync().trim();
    } on FileSystemException {
      return null;
    }
    for (final (pattern, keys) in _rules) {
      if (pattern.hasMatch(name)) return keys;
    }
    return null;
  }

  void close() {
    for (final (device, _) in _open.values) {
      device.close();
    }
    _open.clear();
    _hotplug.close();
    _poller.dispose();
  }
}
