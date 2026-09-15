// Layer 1 — input isolate (Annexe B, `input_isolate.dart`).
//
// Owns the multiplexed, non-blocking evdev poll loop on a dedicated isolate
// so the Flutter UI thread never stalls.
// Communicates with the main isolate over SendPorts using small tagged maps.

import 'dart:async';

import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_linux_ffi/evdev.dart';
import 'input_discovery.dart';

/// Message tags (isolate -> main).
class InputMsg {
  static const String ready = 'ready';
  static const String guide = 'guide';
  static const String learned = 'learned';
  static const String devices = 'devices';
  static const String input = 'input';
  static const String key = 'key';
  static const String activity = 'activity';
  static const String error = 'error';

  const InputMsg._();
}

/// Message tags (main -> isolate).
class InputCmd {
  static const String setBindings = 'setBindings';
  static const String learn = 'learn';
  static const String cancelLearn = 'cancelLearn';
  static const String rescan = 'rescan';
  static const String shutdown = 'shutdown';

  const InputCmd._();
}

/// Touches de navigation unifiées transmises à l'UI.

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

// Linux EV_ABS axis codes
const int _absX = 0x00; // Stick gauche horizontal
const int _absY = 0x01; // Stick gauche vertical
const int _absHat0x = 0x10; // D-pad Hat horizontal
const int _absHat0y = 0x11; // D-pad Hat vertical

const int _stickDeadzone = 16000;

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

  final Set<int> _bindingCodes = {};

  final EvdevPoller _poller = EvdevPoller();

  int _lastActivitySent = 0;
  static const int _activityThrottleMs = 2000;

  int _lastRescanTime = 0;
  static const int _rescanIntervalMs = 3000;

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
        try {
          final list = (raw['bindings'] as List).cast<String>();
          final decoded = list.map(Binding.decode).toList();
          _detector.updateBindings(decoded);
          _bindingCodes
            ..clear()
            ..addAll(decoded.expand((b) => b.codes));
        } catch (e) {
          _out.send(
              {'tag': InputMsg.error, 'message': 'setBindings error: $e'});
        }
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
    final infos = InputDiscovery.scan();
    final targets = infos.map((device) => device.eventPath).toList();
    final discoveryError = InputDiscovery.lastError;
    final unavailable = <String, String>{};

    for (final path in _devices.keys.toList()) {
      if (!targets.contains(path)) {
        _devices.remove(path)?.close();
      }
    }

    for (final path in targets) {
      if (_devices.containsKey(path)) continue;
      try {
        _devices[path] = EvdevDevice.open(path);
      } catch (e) {
        final message = 'Cannot read input device $path: $e';
        unavailable[path] = message;
        _out.send({'tag': InputMsg.error, 'message': message});
      }
    }

    if (discoveryError != null) {
      _out.send({'tag': InputMsg.error, 'message': discoveryError});
    }
    _out.send({
      'tag': InputMsg.devices,
      'list': [
        for (final d in infos)
          {
            'path': d.eventPath,
            'name': d.name,
            'pad': d.isGamepad,
            'status': unavailable.containsKey(d.eventPath)
                ? InputDeviceStatus.unavailable.name
                : InputDeviceStatus.connected.name,
            'error': unavailable[d.eventPath],
          }
      ],
    });
  }

  void _pump() {
    if (!_running) {
      _cleanup();
      return;
    }

    final ready = _poller.wait(_devices.values.toList(growable: false),
        timeout: const Duration(milliseconds: 50));
    if (ready.isNotEmpty) {
      _notifyActivity();
      for (final device in ready) {
        for (final event in device.drainAvailable()) {
          _handleEvent(device.path, event);
        }
      }
    }
    final long = _detector.feedTick();
    if (long != null) {
      _out.send({'tag': InputMsg.guide, 'binding': long.encode()});
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastRescanTime >= _rescanIntervalMs) {
      _lastRescanTime = now;
      final targets = InputDiscovery.listenTargets().toSet();
      final current = _devices.keys.toSet();
      if (targets.length != current.length || !targets.containsAll(current)) {
        _openDevices();
      }
    }

    // With no devices there is no blocking poll to pace the loop.
    Timer(_devices.isEmpty ? const Duration(milliseconds: 50) : Duration.zero,
        _pump);
  }

  void _notifyActivity() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastActivitySent >= _activityThrottleMs) {
      _lastActivitySent = now;
      _out.send({'tag': InputMsg.activity});
    }
  }

  void _handleEvent(String path, InputEvent e) {
    _out.send({
      'tag': InputMsg.input,
      'path': path,
      'type': e.type,
      'code': e.code,
      'value': e.value,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });

    final learner = _learner;
    if (learner != null) {
      final learned = learner.feed(e);
      if (learned != null) {
        _learner = null;
        _out.send({'tag': InputMsg.learned, 'binding': learned.encode()});
      }
      return;
    }

    if (e.isKey) {
      final fired = _detector.feed(e);
      if (fired != null) {
        _out.send({'tag': InputMsg.guide, 'binding': fired.encode()});
      }
      if (!_bindingCodes.contains(e.code)) {
        _emitKeyNav(e);
      }
    } else if (e.isAbs) {
      _emitAxisNav(e);
    }
  }

  void _emitKeyNav(InputEvent e) {
    final nav = _codeToNav[e.code];
    if (nav == null || e.isRepeat) return;
    _sendKey(nav, e.isPress);
  }

  int _lastHatX = 0;
  int _lastHatY = 0;
  int _lastStickX = 0;
  int _lastStickY = 0;

  void _emitAxisNav(InputEvent e) {
    switch (e.code) {
      case _absHat0x:
        _emitDiscreteAxis(e.value, _lastHatX, NavKey.left, NavKey.right);
        _lastHatX = e.value;
        break;
      case _absHat0y:
        _emitDiscreteAxis(e.value, _lastHatY, NavKey.up, NavKey.down);
        _lastHatY = e.value;
        break;
      case _absX:
        final current = _normalizeStick(e.value);
        if (current != _lastStickX) {
          _emitDiscreteAxis(current, _lastStickX, NavKey.left, NavKey.right);
          _lastStickX = current;
        }
        break;
      case _absY:
        final current = _normalizeStick(e.value);
        if (current != _lastStickY) {
          _emitDiscreteAxis(current, _lastStickY, NavKey.up, NavKey.down);
          _lastStickY = current;
        }
        break;
    }
  }

  int _normalizeStick(int raw) {
    if (raw < -_stickDeadzone) return -1;
    if (raw > _stickDeadzone) return 1;
    return 0;
  }

  void _emitDiscreteAxis(int value, int last, NavKey neg, NavKey pos) {
    if (last < 0 && value >= 0) _sendKey(neg, false);
    if (last > 0 && value <= 0) _sendKey(pos, false);
    if (value < 0 && last >= 0) _sendKey(neg, true);
    if (value > 0 && last <= 0) _sendKey(pos, true);
  }

  void _sendKey(NavKey nav, bool pressed) {
    _out.send({
      'tag': InputMsg.key,
      'nav': nav.name,
      'pressed': pressed,
    });
  }

  void _cleanup() {
    for (final d in _devices.values) {
      d.close();
    }
    _devices.clear();
    _poller.dispose();
    _in.close();
  }
}
