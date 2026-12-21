// Touches lues sans grab : un isolate ouvre les nœuds evdev dont le nom
// correspond à une règle et traduit leurs EV_KEY en NavEvent. Les autres
// lecteurs (compositeur, jeu) reçoivent toujours ces touches.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_linux_ffi/evdev.dart';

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
  ReceivePort? _port;
  SendPort? _stop;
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
    final port = ReceivePort();
    _port = port;
    port.listen((message) {
      if (message is SendPort) {
        _stop = message;
      } else if (message is List && !_events.isClosed) {
        _events
            .add(NavEvent(NavKey.values[message[0] as int], message[1] == 1));
      }
    });
    final table = <(String, Map<int, int>)>[
      for (final r in rules)
        (r.name, {for (final e in r.keys.entries) e.key: e.value.index}),
    ];
    try {
      await Isolate.spawn(_main, (port.sendPort, table));
    } on Object catch (e) {
      if (!_events.isClosed) _events.addError(e);
    }
  }

  @override
  Future<void> close() async {
    _stop?.send(null);
    _port?.close();
    await _events.close();
  }
}

void _main((SendPort, List<(String, Map<int, int>)>) args) {
  final (out, raw) = args;
  final rules = [for (final (n, k) in raw) (RegExp(n), k)];
  final control = ReceivePort();
  out.send(control.sendPort);
  var running = true;
  control.listen((_) {
    running = false;
    control.close();
  });

  final open = <String, (EvdevDevice, Map<int, int>)>{};
  final poller = EvdevPoller();
  var lastScan = DateTime.fromMillisecondsSinceEpoch(0);

  void scan() {
    lastScan = DateTime.now();
    final Iterable<FileSystemEntity> nodes;
    try {
      nodes = Directory('/sys/class/input').listSync();
    } on FileSystemException {
      return;
    }
    for (final node in nodes) {
      final id = node.path.split('/').last;
      if (!id.startsWith('event')) continue;
      final path = '/dev/input/$id';
      if (open.containsKey(path)) continue;
      String name;
      try {
        name = File('${node.path}/device/name').readAsStringSync().trim();
      } on FileSystemException {
        continue;
      }
      for (final (pattern, keys) in rules) {
        if (!pattern.hasMatch(name)) continue;
        try {
          open[path] = (EvdevDevice.open(path), keys);
        } on FileSystemException {
          // Pas le droit de lire ce nœud : il est ignoré.
        }
        break;
      }
    }
  }

  Future<void> loop() async {
    while (running) {
      if (DateTime.now().difference(lastScan).inSeconds >= 3) scan();
      final devices = [for (final (d, _) in open.values) d];
      if (devices.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        continue;
      }
      for (final device
          in poller.wait(devices, timeout: const Duration(milliseconds: 200))) {
        final keys = open[device.path]!.$2;
        var events = const <InputEvent>[];
        try {
          events = device.drainAvailable();
        } on Object {
          // Nœud parti entre poll et read : refermé plus bas.
        }
        for (final e in events) {
          final key = keys[e.code];
          // EV_KEY, appui ou relâchement (les répétitions sont ignorées).
          if (e.type == 1 && key != null && e.value != 2) {
            out.send([key, e.value]);
          }
        }
      }
      // Un nœud disparu (manette virtuelle recréée) est refermé puis
      // rouvert au prochain scan.
      open.removeWhere((path, entry) {
        if (File(path).existsSync()) return false;
        entry.$1.close();
        return true;
      });
      // Laisse passer le message d'arrêt.
      await Future<void>.delayed(Duration.zero);
    }
    for (final (d, _) in open.values) {
      d.close();
    }
    poller.dispose();
  }

  unawaited(loop());
}
