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
import 'package:launcher_input_linux/src/device_error.dart';
import 'package:launcher_input_linux/src/input_discovery.dart';
import 'package:launcher_input_linux/src/input_hotplug.dart';
import 'package:launcher_input_linux/src/isolation_state.dart';
import 'package:launcher_input_linux/src/stick_axis_decoder.dart';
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
  // In Linux `<linux/input-event-codes.h>`, `BTN_X == BTN_NORTH (0x133)` and
  // `BTN_Y == BTN_WEST (0x134)`. Xbox/Legion Go drivers emit 0x133 for X and
  // 0x134 for Y.
  GamepadCode.btnNorth: NavKey.x,
  GamepadCode.btnWest: NavKey.y,
  GamepadCode.btnTl: NavKey.l,
  GamepadCode.btnTr: NavKey.r,
  GamepadCode.btnTl2: NavKey.l2,
  GamepadCode.btnTr2: NavKey.r2,
  GamepadCode.btnStart: NavKey.plus,
  GamepadCode.btnSelect: NavKey.minus,
  GamepadCode.btnDpadUp: NavKey.up,
  GamepadCode.btnDpadDown: NavKey.down,
  GamepadCode.btnDpadLeft: NavKey.left,
  GamepadCode.btnDpadRight: NavKey.right,
};

/// Only real gamepads should decode `EV_ABS` into directional navigation.
/// Touchscreens and touchpads report absolute coordinates that do not recenter
/// on release, which would otherwise stick a direction in the repeater.
bool shouldDecodeAbsForDevice(String path, Set<String> gamepadPaths) =>
    gamepadPaths.contains(path);

/// [args]: port of the service, descriptor of the [WakeSignal] it signals
/// after each command, case-insensitive regex patterns for devices to skip,
/// and whether virtual devices (uinput / uhid without physical transport)
/// should be excluded.
void inputIsolateMain((SendPort, int, List<String>, bool) args) {
  final (mainSend, wakeFd, excludedPatterns, excludeVirtualDevices) = args;
  _InputLoop(
    mainSend,
    WakeSignal.attach(wakeFd),
    [for (final p in excludedPatterns) RegExp(p, caseSensitive: false)],
    excludeVirtualDevices: excludeVirtualDevices,
  ).start();
}

class _InputLoop {
  _InputLoop(
    this._out,
    this._wake,
    this._excludedPatterns, {
    required this.excludeVirtualDevices,
  });

  final SendPort _out;
  final WakeSignal _wake;
  final List<RegExp> _excludedPatterns;
  final bool excludeVirtualDevices;
  final ReceivePort _in = ReceivePort();

  final Map<String, EvdevDevice> _devices = {};
  final BindingDetector _detector = BindingDetector([]);
  final StickAxisDecoder _axes = StickAxisDecoder();
  BindingLearner? _learner;
  bool _running = true;

  final Set<int> _bindingCodes = {};

  final FdPoller _poller = FdPoller();
  final InputHotplug _hotplug = InputHotplug();

  /// Raw events are diagnostics: a stick sends hundreds of them per second.
  bool _rawInput = false;

  IsolationState _isolation = const IsolationFree();

  /// Counts successful acquisitions; a release naming another one is stale.
  int _isolationGeneration = 0;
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
          _sendError(InputBackendError('setBindings error: $e'));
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

  void _sendError(InputError error) =>
      _out.send({'tag': InputMsg.error, 'error': error});

  void _sendIsolationStatus(String? message, [int? requestId]) {
    _out.send({
      'tag': InputMsg.isolationStatus,
      if (requestId != null) 'request': requestId,
      'state': _isolation.published.name,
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
      'state': _isolation.published.name,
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
    for (final device in _devices.values) {
      try {
        device.ungrab();
      } catch (_) {
        // Au mieux : un périphérique débranché n'a plus rien à relâcher, et
        // les autres doivent l'être. Pas de journal dans cet isolate.
      }
    }
  }

  void _cancelIsolation(Map<Object?, Object?> raw) {
    final requestId = raw['request'] as int?;
    if (requestId == null) return;
    final next = _isolation.cancel(requestId);
    // A timeout can race the worker's final response. If acquisition already
    // completed, release the owner here so the late cancellation cannot leak
    // a grab. The Dart side ignores this late request/result by request id.
    if (next is IsolationFree && !identical(next, _isolation)) _ungrabAll();
    _isolation = next;
  }

  Future<void> _acquireIsolation(Map<Object?, Object?> raw) async {
    final requestId = raw['request'] as int? ?? 0;
    final acquiring = _isolation.acquire(requestId);
    if (acquiring == null) {
      _sendIsolationResult(InputIsolationResultCode.busy,
          'Isolation is already active.', requestId);
      return;
    }
    if (!_requirementsSupported(raw)) {
      _failAcquisition(acquiring, InputIsolationResultCode.unsupported,
          'Required exclusive evdev capabilities are unavailable; menu must remain non-interactive.');
      return;
    }

    _isolation = acquiring;
    _sendIsolationStatus(null, requestId);
    final timeoutMs = (raw['timeoutMs'] as int? ?? 2000).clamp(1, 60000);
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    // Only a cancellation can change the state while this waits.
    bool cancelled() => switch (_isolation) {
          IsolationAcquiring(:final cancelled) => cancelled,
          _ => false,
        };
    try {
      // Events already queued before EVIOCGRAB must be consumed while the
      // external client still receives them. We only acknowledge acquisition
      // after the kernel reports a neutral state.
      while (_running && !cancelled() && DateTime.now().isBefore(deadline)) {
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
      if (cancelled()) {
        // The caller gave up: nothing may stay grabbed, even what was held
        // before this attempt.
        _ungrabAll();
        _isolation = const IsolationFree(afterFailure: true);
        _sendIsolationResult(InputIsolationResultCode.failed,
            'Isolation request was cancelled.', requestId);
        return;
      }
      if (!_allDevicesNeutral()) {
        _failAcquisition(acquiring, InputIsolationResultCode.timeout,
            'Timed out waiting for keys, sticks and triggers to return to neutral.');
        return;
      }

      try {
        grabMissing(
          _devices.values,
          isGrabbed: (device) => device.isGrabbed,
          grab: (device) => device.grab(),
          ungrab: (device) => device.ungrab(),
        );
      } catch (error) {
        _failAcquisition(acquiring, InputIsolationResultCode.failed,
            'Could not acquire all evdev devices: $error');
        return;
      }

      // The Guide gesture may already be held when acquisition starts. It
      // triggered the hand-off before EVIOCGRAB, so it must not remain latched
      // in the detector and suppress the next Guide press after return.
      _resetDecodedInputState();
      _isolationGeneration++;
      _isolation = acquiring.succeed();
      _sendIsolationStatus(null, requestId);
      _sendIsolationResult(InputIsolationResultCode.acquired, null, requestId);
    } on UnsupportedError catch (error) {
      _failAcquisition(
          acquiring, InputIsolationResultCode.unsupported, error.toString());
    } catch (error) {
      _failAcquisition(
          acquiring, InputIsolationResultCode.failed, error.toString());
    }
  }

  void _failAcquisition(IsolationAcquiring acquiring,
      InputIsolationResultCode code, String message) {
    _isolation = acquiring.fail();
    _sendIsolationStatus(message, acquiring.request);
    _sendIsolationResult(code, message, acquiring.request);
  }

  Future<void> _releaseIsolation(Map<Object?, Object?> raw) async {
    final requestId = raw['request'] as int? ?? 0;
    final requestedGeneration = raw['generation'] as int?;
    final step = _isolation.release(
      staleGeneration: requestedGeneration != null &&
          requestedGeneration != _isolationGeneration,
      anyGrabbed: _devices.values.any((device) => device.isGrabbed),
    );
    final IsolationReleasing releasing;
    switch (step) {
      case ReleaseAnswered(:final code, :final message):
        _sendIsolationResult(code, message, requestId);
        return;
      case ReleaseStarted(:final state):
        releasing = state;
    }

    _isolation = releasing;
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
        _isolation = releasing.fail();
        _sendIsolationResult(
            InputIsolationResultCode.timeout, message, requestId);
        return;
      }
      // All devices are neutral at this point. Clear decoded state before
      // releasing the kernel grabs so menu navigation cannot be replayed into
      // the application and a held Guide cannot stay latched.
      _resetDecodedInputState();
      _ungrabAll();
      _isolation = releasing.succeed();
      _sendIsolationStatus(null, requestId);
      _sendIsolationResult(InputIsolationResultCode.released, null, requestId);
    } catch (error) {
      _isolation = releasing.fail();
      final message = 'Could not release evdev isolation: $error';
      _sendIsolationStatus(message, requestId);
      _sendIsolationResult(InputIsolationResultCode.failed, message, requestId);
    }
  }

  void _openDevices() {
    _hotplug.rearm();
    final previouslyOpen = _devices.keys.toSet();
    final infos = InputDiscovery.scan(
      excludedPatterns: _excludedPatterns,
      excludeVirtualDevices: excludeVirtualDevices,
    );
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
        _axes.removeDevice(path);
      }
    }

    for (final path in targets) {
      if (_devices.containsKey(path)) continue;
      try {
        final device = EvdevDevice.open(path);
        _devices[path] = device;
        if (shouldDecodeAbsForDevice(path, _gamepadPaths)) {
          _axes.configureDevice(
            path,
            rangeX: device.readAbsRange(NavAbsCode.absX),
            rangeY: device.readAbsRange(NavAbsCode.absY),
            rangeRy: device.readAbsRange(NavAbsCode.absRy),
          );
        }
      } catch (e) {
        final error = deviceError(path, e);
        unavailable[path] = error.message;
        if (!_unavailablePaths.contains(path)) _sendError(error);
      }
    }

    final newDiscoveryError = discoveryError != _discoveryError;
    _unavailablePaths = unavailable.keys.toSet();
    _discoveryError = discoveryError;
    if (discoveryError != null && newDiscoveryError) {
      _sendError(InputBackendError(discoveryError));
    }

    if (_isolation case final IsolationAcquired acquired) {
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
        } catch (error) {
          _isolation = acquired.degrade();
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
          'origin': d.origin.name,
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
    return _isolation.inTransition
        ? shortestWait(deadline, _transitionTick)
        : deadline;
  }

  void _dropDevice(String path) {
    _devices.remove(path)?.close();
    _gamepadPaths.remove(path);
    _axes.removeDevice(path);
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
    if (_isolation.inTransition) return;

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
      _emitAxisNav(path, e);
    }
  }

  void _emitKeyNav(InputEvent e) {
    final nav = _codeToNav[e.code];
    if (nav == null || e.isRepeat) return;
    _sendKey(nav, e.isPress);
  }

  void _emitAxisNav(String path, InputEvent e) {
    if (!shouldDecodeAbsForDevice(path, _gamepadPaths)) return;
    for (final event in _axes.feed(path, e)) {
      _sendKey(event.key, event.pressed);
    }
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
    _axes.reset();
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
    _axes.clear();
    _hotplug.close();
    _poller.dispose();
    _in.close();
  }
}
