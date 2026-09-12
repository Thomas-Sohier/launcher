// Layer 1 — InputService facade (Annexe B, `input_service.dart`).
//
// Main-isolate front door to the evdev subsystem. Spawns the input isolate,
// exposes broadcast streams (onGuide, onLearned, onDevices, onKey, onActivity)
// and forwards commands (bindings, learning mode, rescan). Everything above
// this layer (UI, AppController) depends only on these streams — never on FFI.

import 'dart:async';
import 'dart:isolate';

import 'binding.dart';
import 'gamepad.dart';
import 'input_isolate.dart';

export 'input_isolate.dart' show NavKey;

/// A normalised navigation key event surfaced to the UI.
class NavEvent {
  const NavEvent(this.key, this.pressed);
  final NavKey key;
  final bool pressed;
  bool get isDown => pressed;
}

class InputService {
  InputService();

  Isolate? _isolate;
  SendPort? _cmd;
  ReceivePort? _recv;

  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  final _nav = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = StreamController<String>.broadcast();

  /// Fires when a configured Guide gesture is detected (focus-independent).
  Stream<Binding> get onGuide => _guide.stream;

  /// Fires once with the captured gesture during learning mode.
  Stream<Binding> get onLearned => _learned.stream;

  /// Fires whenever the device set changes (hotplug / rescan).
  Stream<List<InputDeviceInfo>> get onDevices => _devices.stream;

  /// Normalised controller navigation for the UI.
  Stream<NavEvent> get onKey => _nav.stream;

  /// Any input at all — used to inhibit idle / force DPMS on (§8, Annexe A),
  /// since a gamepad does not emit libinput events swayidle can see.
  Stream<void> get onActivity => _activity.stream;

  /// Non-fatal input errors (e.g. a device that can't be opened).
  Stream<String> get onError => _errors.stream;

  final Completer<void> _started = Completer<void>();

  /// Boots the input isolate and waits until it is ready.
  Future<void> start(List<Binding> bindings) async {
    final recv = ReceivePort();
    _recv = recv;
    recv.listen(_onMessage);
    _isolate = await Isolate.spawn(inputIsolateMain, recv.sendPort,
        debugName: 'evdev-input');
    await _started.future;
    setBindings(bindings);
  }

  void _onMessage(dynamic raw) {
    if (raw is! Map) return;
    switch (raw['tag']) {
      case InputMsg.ready:
        _cmd = raw['port'] as SendPort;
        if (!_started.isCompleted) _started.complete();
        break;
      case InputMsg.guide:
        _guide.add(Binding.decode(raw['binding'] as String));
        break;
      case InputMsg.learned:
        _learned.add(Binding.decode(raw['binding'] as String));
        break;
      case InputMsg.devices:
        final list = (raw['list'] as List).map((e) {
          final m = e as Map;
          return InputDeviceInfo(
            eventPath: m['path'] as String,
            name: m['name'] as String,
            isGamepad: m['pad'] as bool,
          );
        }).toList();
        _devices.add(list);
        break;
      case InputMsg.key:
        final nav = NavKey.values.byName(raw['nav'] as String);
        _nav.add(NavEvent(nav, raw['pressed'] as bool));
        break;
      case InputMsg.activity:
        _activity.add(null);
        break;
      case InputMsg.error:
        _errors.add(raw['message'] as String);
        break;
    }
  }

  void setBindings(List<Binding> bindings) {
    _cmd?.send({
      'tag': InputCmd.setBindings,
      'bindings': bindings.map((b) => b.encode()).toList(),
    });
  }

  /// Enters learning mode; the next gesture arrives on [onLearned].
  void learnNext() => _cmd?.send({'tag': InputCmd.learn});
  void cancelLearn() => _cmd?.send({'tag': InputCmd.cancelLearn});

  /// Forces a device rescan (call on udev hotplug — see TODO in gamepad.dart).
  void rescan() => _cmd?.send({'tag': InputCmd.rescan});

  Future<void> dispose() async {
    _cmd?.send({'tag': InputCmd.shutdown});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    _isolate?.kill(priority: Isolate.immediate);
    _recv?.close();
    await _guide.close();
    await _learned.close();
    await _devices.close();
    await _nav.close();
    await _activity.close();
    await _errors.close();
  }
}
