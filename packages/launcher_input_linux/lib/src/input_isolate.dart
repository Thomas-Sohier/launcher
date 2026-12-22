// Layer 1 — input isolate (Annexe B, `input_isolate.dart`).
//
// Owns the multiplexed, non-blocking evdev poll loop on a dedicated isolate
// so the Flutter UI thread never stalls.
// Communicates with the main isolate over SendPorts using small tagged maps.
//
// The loop sleeps in poll() without timeout between two events. It wakes for a
// device, for a change in /dev/input, for a command (the service signals the
// eventfd after each message) or when a long press is due.

import 'dart:async';
import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/input_discovery.dart';
import 'package:launcher_input_linux/src/input_hotplug.dart';
import 'package:launcher_linux_ffi/evdev.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';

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
  static const String isolationStatus = 'isolationStatus';
  static const String isolationResult = 'isolationResult';

  const InputMsg._();
}

/// Message tags (main -> isolate).
class InputCmd {
  static const String setBindings = 'setBindings';
  static const String learn = 'learn';
  static const String cancelLearn = 'cancelLearn';
  static const String rescan = 'rescan';
  static const String shutdown = 'shutdown';

  /// Whether raw events (`InputMsg.input`) are wanted.
  static const String rawInput = 'rawInput';
  static const String acquireIsolation = 'acquireIsolation';
  static const String releaseIsolation = 'releaseIsolation';
  static const String cancelIsolation = 'cancelIsolation';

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

/// [args]: port of the service, descriptor of the [WakeSignal] it signals
/// after each command.
void inputIsolateMain((SendPort, int) args) {
  final (mainSend, wakeFd) = args;
  _InputLoop(mainSend, WakeSignal.attach(wakeFd)).start();
}

class _InputLoop {
  _InputLoop(this._out, this._wake);

  final SendPort _out;
  final WakeSignal _wake;
  final ReceivePort _in = ReceivePort();

  final Map<String, EvdevDevice> _devices = {};
  final BindingDetector _detector = BindingDetector([]);
  BindingLearner? _learner;
  bool _running = true;

  final Set<int> _bindingCodes = {};

  final FdPoller _poller = FdPoller();
  final InputHotplug _hotplug = InputHotplug();

  /// Raw events are diagnostics: a stick sends hundreds of them per second.
  bool _rawInput = false;

  InputIsolationState _isolationState = InputIsolationState.released;
  int _isolationGeneration = 0;
  bool _isolationOperation = false;
  int? _activeIsolationRequest;
  int? _isolationOwnerRequest;
  int? _cancelledIsolationRequest;
  bool _transitioning = false;
  final Set<String> _grabbedPaths = {};
  Set<String> _gamepadPaths = {};
  Set<String> _unavailablePaths = {};
  String? _discoveryError;

  int _lastActivitySent = 0;
  static const int _activityThrottleMs = 2000;

  /// Last device list sent, to tell only about actual changes.
  String? _sentDevices;

  /// Pace of an isolation hand-off, which checks the devices on timers.
  static const _transitionTick = Duration(milliseconds: 20);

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
      case InputCmd.learn:
        _learner = BindingLearner();
      case InputCmd.cancelLearn:
        _learner = null;
      case InputCmd.rescan:
        _openDevices();
      case InputCmd.acquireIsolation:
        unawaited(_acquireIsolation(raw));
      case InputCmd.releaseIsolation:
        unawaited(_releaseIsolation(raw));
      case InputCmd.cancelIsolation:
        _cancelIsolation(raw);
      case InputCmd.rawInput:
        _rawInput = raw['enabled'] as bool;
      case InputCmd.shutdown:
        _running = false;
    }
  }

  void _sendIsolationStatus(String? message, [int? requestId]) {
    _out.send({
      'tag': InputMsg.isolationStatus,
      if (requestId != null) 'request': requestId,
      'state': _isolationState.name,
      'generation': _isolationGeneration,
      'message': message,
    });
  }

  void _sendIsolationResult(
      InputIsolationResultCode code, String? message, int requestId) {
    _out.send({
      'tag': InputMsg.isolationResult,
      'request': requestId,
      'code': code.name,
      'state': _isolationState.name,
      'generation': _isolationGeneration,
      'message': message,
    });
  }

  bool _requirementsSupported(Map<Object?, Object?> raw) {
    final requireGrab = raw['requireGrab'] as bool? ?? true;
    final requireNeutral = raw['requireNeutral'] as bool? ?? true;
    final requireHotplug = raw['requireHotplug'] as bool? ?? false;
    if (_unavailablePaths.isNotEmpty || _discoveryError != null) return false;
    // This worker has a best-effort rescan, not an atomic kernel hotplug
    // boundary. Never report that as a continuous guarantee.
    return (!requireGrab || _devices.values.every((d) => d.supportsGrab)) &&
        (!requireNeutral || _devices.values.every((d) => d.supportsGrab)) &&
        !requireHotplug;
  }

  bool _allDevicesNeutral() {
    for (final device in _devices.values) {
      if (!device.isOpen ||
          !device
              .readCurrentState(
                  inspectAxes: _gamepadPaths.contains(device.path))
              .isNeutral) {
        return false;
      }
    }
    return true;
  }

  void _ungrabAll() {
    for (final path in _grabbedPaths.toList()) {
      final device = _devices[path];
      try {
        device?.ungrab();
      } catch (_) {
        // Au mieux : un périphérique débranché n'a plus rien à relâcher, et
        // les autres doivent l'être. Pas de journal dans cet isolate.
      }
      _grabbedPaths.remove(path);
    }
  }

  bool _isIsolationCancelled(int requestId) =>
      _cancelledIsolationRequest == requestId;

  void _cancelIsolation(Map<Object?, Object?> raw) {
    final requestId = raw['request'] as int?;
    if (requestId == null) return;
    if (_activeIsolationRequest == requestId) {
      _cancelledIsolationRequest = requestId;
      return;
    }
    // A timeout can race the worker's final response. If acquisition already
    // completed, release the owner here so the late cancellation cannot leak
    // a grab. The Dart side ignores this late request/result by request id.
    if (_isolationOwnerRequest == requestId && !_isolationOperation) {
      _ungrabAll();
      _isolationOwnerRequest = null;
      _isolationState = InputIsolationState.released;
    }
  }

  Future<void> _acquireIsolation(Map<Object?, Object?> raw) async {
    final requestId = raw['request'] as int? ?? 0;
    if (_isolationOperation ||
        _isolationState == InputIsolationState.acquired) {
      _sendIsolationResult(InputIsolationResultCode.busy,
          'Isolation is already active.', requestId);
      return;
    }
    if (!_requirementsSupported(raw)) {
      _isolationState = InputIsolationState.failed;
      const message =
          'Required exclusive evdev capabilities are unavailable; menu must remain non-interactive.';
      _sendIsolationStatus(message, requestId);
      _sendIsolationResult(
          InputIsolationResultCode.unsupported, message, requestId);
      return;
    }

    _isolationOperation = true;
    _activeIsolationRequest = requestId;
    _cancelledIsolationRequest = null;
    _transitioning = true;
    _isolationState = InputIsolationState.acquiring;
    _sendIsolationStatus(null, requestId);
    final timeoutMs = (raw['timeoutMs'] as int? ?? 2000).clamp(1, 60000);
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    try {
      // Events already queued before EVIOCGRAB must be consumed while the
      // external client still receives them. We only acknowledge acquisition
      // after the kernel reports a neutral state.
      while (_running &&
          !_isIsolationCancelled(requestId) &&
          DateTime.now().isBefore(deadline)) {
        for (final device in _devices.values) {
          for (final event in device.drainAvailable()) {
            _handleEvent(device.path, event);
          }
        }
        if (_allDevicesNeutral()) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!_running) {
        _sendIsolationResult(InputIsolationResultCode.failed,
            'Input worker stopped during acquisition.', requestId);
        return;
      }
      if (_isIsolationCancelled(requestId)) {
        _isolationState = InputIsolationState.failed;
        _sendIsolationResult(InputIsolationResultCode.failed,
            'Isolation request was cancelled.', requestId);
        return;
      }
      if (!_allDevicesNeutral()) {
        _isolationState = InputIsolationState.failed;
        const message =
            'Timed out waiting for keys, sticks and triggers to return to neutral.';
        _sendIsolationStatus(message, requestId);
        _sendIsolationResult(
            InputIsolationResultCode.timeout, message, requestId);
        return;
      }

      try {
        for (final device in _devices.values) {
          device.grab();
          _grabbedPaths.add(device.path);
        }
        if (_isIsolationCancelled(requestId)) {
          _ungrabAll();
          _isolationState = InputIsolationState.failed;
          _sendIsolationResult(InputIsolationResultCode.failed,
              'Isolation request was cancelled.', requestId);
          return;
        }
      } catch (error) {
        _ungrabAll();
        _isolationState = InputIsolationState.failed;
        final message = 'Could not acquire all evdev devices: $error';
        _sendIsolationStatus(message, requestId);
        _sendIsolationResult(
            InputIsolationResultCode.failed, message, requestId);
        return;
      }

      // The Guide gesture may already be held when acquisition starts. It
      // triggered the hand-off before EVIOCGRAB, so it must not remain latched
      // in the detector and suppress the next Guide press after return.
      _resetDecodedInputState();
      _isolationGeneration++;
      _isolationOwnerRequest = requestId;
      _isolationState = InputIsolationState.acquired;
      _sendIsolationStatus(null, requestId);
      _sendIsolationResult(InputIsolationResultCode.acquired, null, requestId);
    } on UnsupportedError catch (error) {
      _ungrabAll();
      _isolationState = InputIsolationState.failed;
      _sendIsolationStatus(error.toString(), requestId);
      _sendIsolationResult(
          InputIsolationResultCode.unsupported, error.toString(), requestId);
    } catch (error) {
      _ungrabAll();
      _isolationState = InputIsolationState.failed;
      _sendIsolationStatus(error.toString(), requestId);
      _sendIsolationResult(
          InputIsolationResultCode.failed, error.toString(), requestId);
    } finally {
      if (_activeIsolationRequest == requestId) {
        _activeIsolationRequest = null;
      }
      if (_cancelledIsolationRequest == requestId) {
        _cancelledIsolationRequest = null;
      }
      _transitioning = false;
      _isolationOperation = false;
    }
  }

  Future<void> _releaseIsolation(Map<Object?, Object?> raw) async {
    final requestId = raw['request'] as int? ?? 0;
    final requestedGeneration = raw['generation'] as int?;
    if (_isolationState != InputIsolationState.acquired &&
        _grabbedPaths.isEmpty) {
      _sendIsolationResult(InputIsolationResultCode.released, null, requestId);
      return;
    }
    if (requestedGeneration != null &&
        requestedGeneration != _isolationGeneration) {
      _sendIsolationResult(InputIsolationResultCode.staleGeneration,
          'Isolation generation is no longer current.', requestId);
      return;
    }
    if (_isolationOperation) {
      _sendIsolationResult(InputIsolationResultCode.busy,
          'Isolation transition is active.', requestId);
      return;
    }

    _isolationOperation = true;
    _transitioning = true;
    _isolationState = InputIsolationState.releasing;
    _sendIsolationStatus(null, requestId);
    final timeoutMs = (raw['timeoutMs'] as int? ?? 2000).clamp(1, 60000);
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    try {
      while (_running && DateTime.now().isBefore(deadline)) {
        for (final device in _devices.values) {
          // Consume and discard menu gestures while waiting. They must not be
          // replayed into the application after the grab is released.
          device.drainAvailable();
        }
        if (_allDevicesNeutral()) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!_allDevicesNeutral()) {
        const message =
            'Timed out waiting for menu buttons and axes to be released; devices remain grabbed.';
        _sendIsolationStatus(message, requestId);
        // Keep the grab and the failed state explicit. A later release retry
        // can then wait for the user to let go; silently ungrabbing here could
        // re-introduce a held button into the remote client.
        _isolationState = InputIsolationState.failed;
        _sendIsolationResult(
            InputIsolationResultCode.timeout, message, requestId);
        return;
      }
      // All devices are neutral at this point. Clear decoded state before
      // releasing the kernel grabs so menu navigation cannot be replayed into
      // the application and a held Guide cannot stay latched.
      _resetDecodedInputState();
      _ungrabAll();
      _isolationOwnerRequest = null;
      _isolationState = InputIsolationState.released;
      _sendIsolationStatus(null, requestId);
      _sendIsolationResult(InputIsolationResultCode.released, null, requestId);
    } catch (error) {
      _isolationState = InputIsolationState.failed;
      final message = 'Could not release evdev isolation: $error';
      _sendIsolationStatus(message, requestId);
      _sendIsolationResult(InputIsolationResultCode.failed, message, requestId);
    } finally {
      _transitioning = false;
      _isolationOperation = false;
    }
  }

  void _openDevices() {
    _hotplug.rearm();
    final previouslyOpen = _devices.keys.toSet();
    final infos = InputDiscovery.scan();
    final targets = infos.map((device) => device.eventPath).toList();
    _gamepadPaths = {
      for (final info in infos)
        if (info.isGamepad) info.eventPath,
    };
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
        if (!_unavailablePaths.contains(path)) {
          _out.send({'tag': InputMsg.error, 'message': message});
        }
      }
    }

    final newDiscoveryError = discoveryError != _discoveryError;
    _unavailablePaths = unavailable.keys.toSet();
    _discoveryError = discoveryError;
    if (discoveryError != null && newDiscoveryError) {
      _out.send({'tag': InputMsg.error, 'message': discoveryError});
    }

    if (_isolationState == InputIsolationState.acquired) {
      // Best effort only: a device plugged between two scans is outside the
      // continuous guarantee advertised by the contract. Never drop grabs
      // from already isolated devices when a new device cannot be acquired:
      // doing so would silently expose the whole menu to the host.
      for (final path
          in _devices.keys.where((path) => !previouslyOpen.contains(path))) {
        final device = _devices[path]!;
        try {
          if (!device
              .readCurrentState(inspectAxes: _gamepadPaths.contains(path))
              .isNeutral) {
            throw StateError('new device is not neutral');
          }
          device.grab();
          _grabbedPaths.add(path);
        } catch (error) {
          try {
            device.ungrab();
          } catch (_) {
            // Au mieux : l'échec d'isolement est signalé juste après.
          }
          _isolationState = InputIsolationState.failed;
          _sendIsolationStatus(
              'Hotplugged device $path could not be isolated: $error');
          break;
        }
      }
    }
    final list = [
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
    ];
    final described = '$list';
    if (described == _sentDevices) return;
    _sentDevices = described;
    _out.send({'tag': InputMsg.devices, 'list': list});
  }

  void _pump() {
    if (!_running) {
      _cleanup();
      return;
    }

    final ready = _poller.wait([
      _wake.fd,
      if (_hotplug.fd case final fd?) fd,
      for (final device in _devices.values) device.fd,
    ], timeout: _nextDeadline());
    if (ready.readable.contains(_wake.fd)) _wake.clear();
    if (ready.readable.contains(_hotplug.fd)) _hotplug.changed();
    for (final device in _devices.values.toList(growable: false)) {
      if (ready.readable.contains(device.fd)) {
        _notifyActivity();
        for (final event in device.drainAvailable()) {
          _handleEvent(device.path, event);
        }
      }
      // Unplugged: poll() would report it for ever.
      if (ready.failed.contains(device.fd)) _dropDevice(device.path);
    }
    final long = _detector.feedTick();
    if (long != null) {
      _out.send({'tag': InputMsg.guide, 'binding': long.encode()});
    }
    if (_hotplug.isDue) _openDevices();

    // Commands and hand-off timers run before the next wait.
    Timer.run(_pump);
  }

  /// How long nothing may happen before the loop has work; null: for ever.
  Duration? _nextDeadline() {
    final deadline = shortestWait(_detector.untilTick, _hotplug.untilDue);
    return _isolationOperation
        ? shortestWait(deadline, _transitionTick)
        : deadline;
  }

  void _dropDevice(String path) {
    _devices.remove(path)?.close();
    _grabbedPaths.remove(path);
    // The list is read again even if /dev/input says nothing.
    _hotplug.changed();
  }

  void _notifyActivity() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastActivitySent >= _activityThrottleMs) {
      _lastActivitySent = now;
      _out.send({'tag': InputMsg.activity});
    }
  }

  void _handleEvent(String path, InputEvent e) {
    if (_rawInput) {
      _out.send({
        'tag': InputMsg.input,
        'path': path,
        'type': e.type,
        'code': e.code,
        'value': e.value,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    }

    // During hand-off/release, raw diagnostics remain observable but no local
    // navigation or Guide action can race the acknowledgement.
    if (_transitioning) return;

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
      case _absHat0y:
        _emitDiscreteAxis(e.value, _lastHatY, NavKey.up, NavKey.down);
        _lastHatY = e.value;
      case _absX:
        final current = _normalizeStick(e.value);
        if (current != _lastStickX) {
          _emitDiscreteAxis(current, _lastStickX, NavKey.left, NavKey.right);
          _lastStickX = current;
        }
      case _absY:
        final current = _normalizeStick(e.value);
        if (current != _lastStickY) {
          _emitDiscreteAxis(current, _lastStickY, NavKey.up, NavKey.down);
          _lastStickY = current;
        }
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

  void _resetDecodedInputState() {
    _detector.reset();
    _lastHatX = 0;
    _lastHatY = 0;
    _lastStickX = 0;
    _lastStickY = 0;
  }

  void _cleanup() {
    // Do not rely solely on isolate death to release EVIOCGRAB. This path is
    // also used for an orderly shutdown and therefore restores every handle
    // before disposing native buffers.
    _ungrabAll();
    for (final d in _devices.values) {
      d.close();
    }
    _devices.clear();
    _hotplug.close();
    _poller.dispose();
    _in.close();
  }
}
