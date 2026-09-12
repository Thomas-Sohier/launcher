// Layer 1 — input isolate (Annexe B, `input_isolate.dart`).
//
// Owns the blocking evdev poll loop on a dedicated isolate so the Flutter UI
// thread never stalls. Communicates with the main isolate over SendPorts using
// small tagged maps. The main-isolate facade is [InputService].

import 'dart:async';
import 'dart:isolate';

import 'binding.dart';
import 'evdev_ffi.dart';
import 'gamepad.dart';

/// Message tags (isolate -> main).
class InputMsg {
  static const String ready = 'ready'; // {port: SendPort}
  static const String guide = 'guide'; // {binding: String}
  static const String learned = 'learned'; // {binding: String}
  static const String devices = 'devices'; // {list: [ {path,name,pad} ]}
  static const String key = 'key'; // {nav: String, pressed: bool}
  static const String activity = 'activity'; // {} — any input, for idle inhibit
  static const String error = 'error'; // {message: String}

  const InputMsg._();
}

/// Message tags (main -> isolate).
class InputCmd {
  static const String setBindings = 'setBindings'; // {bindings: [String]}
  static const String learn = 'learn'; // {} — capture next gesture
  static const String cancelLearn = 'cancelLearn';
  static const String rescan = 'rescan';
  static const String shutdown = 'shutdown';

  const InputCmd._();
}

/// Normalised navigation keys derived from raw evdev, so the UI does not need
/// to know controller codes.
enum NavKey { up, down, left, right, a, b, x, y, l, r, plus, minus }

const Map<int, NavKey> _codeToNav = {
  GamepadCode.btnSouth: NavKey.a,
  GamepadCode.btnEast: NavKey.b,
  GamepadCode.btnWest: NavKey.x,
  GamepadCode.btnNorth: NavKey.y,
  GamepadCode.btnTl: NavKey.l,
  GamepadCode.btnTr: NavKey.r,
  GamepadCode.btnStart: NavKey.plus,
  GamepadCode.btnSelect: NavKey.minus,
  GamepadCode.btnDpadUp: NavKey.up,
  GamepadCode.btnDpadDown: NavKey.down,
  GamepadCode.btnDpadLeft: NavKey.left,
  GamepadCode.btnDpadRight: NavKey.right,
};

// ABS axis codes for the d-pad hat.
const int _absHat0x = 0x10;
const int _absHat0y = 0x11;

/// Isolate entry point. [mainSend] is the port the main isolate is listening
/// on; the first thing we do is hand back our own command port.
void inputIsolateMain(SendPort mainSend) {
  final loop = _InputLoop(mainSend);
  loop.start();
}

class _InputLoop {
  _InputLoop(this._out);

  final SendPort _out;
  final ReceivePort _in = ReceivePort();

  final Map<String, EvdevDevice> _devices = {};
  final BindingDetector _detector = BindingDetector([]);
  BindingLearner? _learner;
  bool _running = true;

  /// Key codes that participate in a Guide binding. Nav is suppressed for these
  /// so a combo like Start+Select (mapped to +/- section nav) doesn't also
  /// trigger navigation while it fires the Guide gesture (§7 vigilance).
  final Set<int> _bindingCodes = {};

  /// Cheap hotplug: the input layer has no udev listener, so we re-scan the
  /// device set periodically (spec's "plan B" polling, §8) and only re-open
  /// when membership actually changed.
  DateTime _lastRescan = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _rescanInterval = Duration(seconds: 3);

  void start() {
    _out.send({'tag': InputMsg.ready, 'port': _in.sendPort});
    _in.listen(_onCommand);
    _openDevices();
    _pump();
  }

  void _onCommand(dynamic raw) {
    if (raw is! Map) return;
    switch (raw['tag']) {
      case InputCmd.setBindings:
        final list = (raw['bindings'] as List).cast<String>();
        _detector.bindings = list.map(Binding.decode).toList();
        _bindingCodes
          ..clear()
          ..addAll(_detector.bindings.expand((b) => b.codes));
        break;
      case InputCmd.learn:
        _learner = BindingLearner();
        break;
      case InputCmd.cancelLearn:
        _learner = null;
        break;
      case InputCmd.rescan:
        _openDevices();
        break;
      case InputCmd.shutdown:
        _running = false;
        break;
    }
  }

  void _openDevices() {
    final targets = InputDiscovery.listenTargets();
    // Close nodes that vanished (hotplug unplug).
    for (final path in _devices.keys.toList()) {
      if (!targets.contains(path)) {
        _devices.remove(path)?.close();
      }
    }
    // Open new nodes.
    for (final path in targets) {
      if (_devices.containsKey(path)) continue;
      try {
        _devices[path] = EvdevDevice.open(path);
      } catch (e) {
        _out.send({'tag': InputMsg.error, 'message': 'open $path: $e'});
      }
    }
    final infos = InputDiscovery.scan();
    _out.send({
      'tag': InputMsg.devices,
      'list': [
        for (final d in infos)
          {'path': d.eventPath, 'name': d.name, 'pad': d.isGamepad}
      ],
    });
  }

  /// The core loop. Runs on the isolate's microtask/timer queue via repeated
  /// scheduling so incoming commands are still serviced between polls.
  void _pump() {
    if (!_running) {
      for (final d in _devices.values) {
        d.close();
      }
      _in.close();
      return;
    }

    // Poll each device with a short timeout; the aggregate cadence keeps
    // latency low while leaving room for command handling.
    for (final device in _devices.values.toList()) {
      final events = device.readAvailable(const Duration(milliseconds: 4));
      if (events.isNotEmpty) {
        _out.send({'tag': InputMsg.activity});
      }
      for (final e in events) {
        _handleEvent(e);
      }
    }

    // Long-press maturation.
    final long = _detector.feedTick();
    if (long != null) {
      _out.send({'tag': InputMsg.guide, 'binding': long.encode()});
    }

    // Periodic hotplug re-scan (cheap; only re-opens on membership change).
    final now = DateTime.now();
    if (now.difference(_lastRescan) >= _rescanInterval) {
      _lastRescan = now;
      final targets = InputDiscovery.listenTargets().toSet();
      final current = _devices.keys.toSet();
      if (targets.length != current.length || !targets.containsAll(current)) {
        _openDevices();
      }
    }

    // Re-schedule promptly.
    Timer(const Duration(milliseconds: 1), _pump);
  }

  void _handleEvent(InputEvent e) {
    // Learning mode consumes events exclusively.
    final learner = _learner;
    if (learner != null) {
      final learned = learner.feed(e);
      if (learned != null) {
        _learner = null;
        _out.send({'tag': InputMsg.learned, 'binding': learned.encode()});
      }
      return;
    }

    // Guide binding detection.
    if (e.isKey) {
      final fired = _detector.feed(e);
      if (fired != null) {
        _out.send({'tag': InputMsg.guide, 'binding': fired.encode()});
      }
      // Don't drive navigation with a key that's part of a Guide binding.
      if (!_bindingCodes.contains(e.code)) _emitNav(e);
    } else if (e.type == evAbs) {
      _emitHatNav(e);
    }
  }

  void _emitNav(InputEvent e) {
    final nav = _codeToNav[e.code];
    if (nav == null) return;
    if (e.value == 2) return; // ignore autorepeat
    _out.send({
      'tag': InputMsg.key,
      'nav': nav.name,
      'pressed': e.value == 1,
    });
  }

  // Track hat state so we can synthesise press/release for the d-pad.
  int _lastHatX = 0;
  int _lastHatY = 0;

  void _emitHatNav(InputEvent e) {
    if (e.code == _absHat0x) {
      _emitHatAxis(e.value, _lastHatX, NavKey.left, NavKey.right);
      _lastHatX = e.value;
    } else if (e.code == _absHat0y) {
      _emitHatAxis(e.value, _lastHatY, NavKey.up, NavKey.down);
      _lastHatY = e.value;
    }
  }

  void _emitHatAxis(int value, int last, NavKey neg, NavKey pos) {
    // Release the previous direction.
    if (last < 0) _sendKey(neg, false);
    if (last > 0) _sendKey(pos, false);
    // Press the new one.
    if (value < 0) _sendKey(neg, true);
    if (value > 0) _sendKey(pos, true);
  }

  void _sendKey(NavKey nav, bool pressed) =>
      _out.send({'tag': InputMsg.key, 'nav': nav.name, 'pressed': pressed});
}
