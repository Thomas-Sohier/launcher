// Layer 1 — InputService facade (Annexe B, `input_service.dart`).
//
// Main-isolate front door to the evdev subsystem. Spawns the input isolate,
// exposes broadcast streams (onGuide, onLearned, onDevices, onKey, onActivity)
// and forwards commands (bindings, learning mode, rescan). Everything above
// this layer (UI, AppController) depends only on these streams — never on FFI.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/input_isolate.dart';
import 'package:launcher_linux_ffi/evdev.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';
import 'package:logging/logging.dart';

final _log = Logger('input');

/// The service is single-use: it only moves down this list.
sealed class _Life {
  const _Life();
}

final class _Unstarted extends _Life {
  const _Unstarted();
}

/// Waiting for the isolate to send its command port; [ready] fails if it
/// cannot.
final class _Starting extends _Life {
  _Starting();

  final Completer<void> ready = Completer<void>();
}

final class _Running extends _Life {
  const _Running(this.commands);

  final SendPort commands;
}

final class _Disposed extends _Life {
  const _Disposed();
}

class LinuxInputService implements InputService {
  LinuxInputService({
    this.excludedDevicePatterns = const [],
    this.excludeVirtualDevices = false,
  });

  /// Case-insensitive regex patterns matched against device names to skip
  /// during discovery (never opened or grabbed).
  final List<String> excludedDevicePatterns;

  /// When true, skips virtual input devices (uinput / uhid without physical
  /// transport) while keeping real USB and Bluetooth controllers.
  final bool excludeVirtualDevices;

  _Life _life = const _Unstarted();
  Isolate? _isolate;

  /// Wakes the isolate after each command; closed once it has exited.
  WakeSignal? _wake;
  ReceivePort? _recv;
  ReceivePort? _errorPort;
  ReceivePort? _exitPort;
  final _exited = Completer<void>();
  Future<void>? _disposal;

  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();

  /// Raw events cross the isolates only while someone listens.
  late final _inputs = StreamController<DeviceInputEvent>.broadcast(
    onListen: () => _sendRawInput(true),
    onCancel: () => _sendRawInput(false),
  );
  final _nav = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = InputErrorChannel();
  final _isolation = StreamController<InputIsolationStatus>.broadcast();
  InputIsolationState _isolationState = InputIsolationState.released;
  int _isolationGeneration = 0;
  int _nextIsolationRequest = 0;

  /// The request sent to the worker and not answered yet.
  ({int request, Completer<InputIsolationResult> result})? _pending;

  // Cache mémoire synchrone des périphériques actuels
  List<InputDeviceInfo> _currentDevices = const [];

  /// Périphériques d'entrée actuellement disponibles (lecture synchrone sans attendre le stream).
  @override
  List<InputDeviceInfo> get currentDevices => _currentDevices;

  /// Émis lorsqu'un geste Guide (Xbox / PS / Home) est validé.
  @override
  Stream<Binding> get onGuide => _guide.stream;

  /// Émis avec le geste appris lors du mode capture.
  @override
  Stream<Binding> get onLearned => _learned.stream;

  /// Émis à chaque variation de la liste des périphériques (Hotplug / Déconnexion).
  @override
  Stream<List<InputDeviceInfo>> get onDevices => _devices.stream;

  @override
  Stream<DeviceInputEvent> get onInput => _inputs.stream;

  /// Touches de direction et boutons de navigation normalisés.
  @override
  Stream<NavEvent> get onKey => _nav.stream;

  /// Impulsion d'activité (toutes touches/axes confondus) pour maintenir l'écran allumé.
  @override
  Stream<void> get onActivity => _activity.stream;

  /// Erreurs non-bloquantes (nœud evdev inaccessible, permissions).
  @override
  Stream<InputError> get onError => _errors.stream;

  @override
  InputIsolationCapabilities get isolationCapabilities {
    if (!Platform.isLinux || !EvdevDevice.supportsExclusiveGrab) {
      return const InputIsolationCapabilities.none(
          limitation:
              'The libc ioctl backend required by EVIOCGRAB is unavailable.');
    }
    return const InputIsolationCapabilities(
      evdevGrab: true,
      neutralState: true,
      hotplugReacquisition: true,
      continuousHotplugCoverage: false,
      limitation:
          'Only discovered /dev/input/event* nodes are covered. SDL, hidraw, '
          'network or compositor paths are not controlled; hotplug coverage '
          'is best effort right after a device appears.',
    );
  }

  @override
  InputIsolationState get isolationState => _isolationState;

  @override
  Stream<InputIsolationStatus> get onIsolation => _isolation.stream;

  InputIsolationResult _notStartedResult() => const InputIsolationResult(
        code: InputIsolationResultCode.notStarted,
        state: InputIsolationState.failed,
        generation: 0,
        message: 'Linux input service is not active.',
      );

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) {
    if (_life is! _Running) return Future.value(_notStartedResult());
    if (!isolationCapabilities.satisfies(requirements)) {
      _isolationState = InputIsolationState.failed;
      final result = InputIsolationResult.unsupported(
          message: isolationCapabilities.limitation);
      _isolation.add(InputIsolationStatus(
        state: _isolationState,
        generation: _isolationGeneration,
        message: result.message,
        devices: _currentDevices,
      ));
      return Future.value(result);
    }
    if (_pending != null) {
      return Future.value(const InputIsolationResult(
        code: InputIsolationResultCode.busy,
        state: InputIsolationState.acquiring,
        generation: 0,
        message: 'Another isolation operation is pending.',
      ));
    }
    final completer = Completer<InputIsolationResult>();
    final request = ++_nextIsolationRequest;
    _pending = (request: request, result: completer);
    _send({
      'tag': InputCmd.acquireIsolation,
      'request': request,
      'timeoutMs': timeout.inMilliseconds,
      'requireGrab': requirements.requireEvdevGrab,
      'requireNeutral': requirements.requireNeutralState,
      'requireHotplug': requirements.requireHotplugCoverage,
    });
    return _awaitIsolationResult(
      completer.future,
      request,
      timeout,
      cancelAcquireOnTimeout: true,
    );
  }

  Future<InputIsolationResult> _awaitIsolationResult(
    Future<InputIsolationResult> future,
    int request,
    Duration timeout, {
    required bool cancelAcquireOnTimeout,
  }) async {
    try {
      return await future.timeout(timeout + const Duration(milliseconds: 100));
    } on TimeoutException {
      if (_pending?.request == request) {
        if (cancelAcquireOnTimeout) {
          // The worker may have passed its neutral-state wait while the
          // response was queued. Cancel the request there as well, otherwise
          // it could acquire EVIOCGRAB after this future has failed and leak
          // the grab without an owner.
          try {
            _send({
              'tag': InputCmd.cancelIsolation,
              'request': request,
            });
          } catch (error) {
            _log.warning('isolation not cancelled: $error');
          }
        }
        _pending = null;
        _markIsolationFailed(
            'Isolation request timed out in the input service.');
      }
      return InputIsolationResult(
        code: InputIsolationResultCode.timeout,
        state: _isolationState,
        generation: _isolationGeneration,
        message: 'Isolation request timed out.',
      );
    }
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) {
    if (_life is! _Running) return Future.value(_notStartedResult());
    if (_isolationState == InputIsolationState.released) {
      return Future.value(InputIsolationResult(
        code: InputIsolationResultCode.released,
        state: _isolationState,
        generation: _isolationGeneration,
        message: 'Isolation was not active.',
      ));
    }
    if (_pending != null) {
      return Future.value(const InputIsolationResult(
        code: InputIsolationResultCode.busy,
        state: InputIsolationState.releasing,
        generation: 0,
        message: 'Another isolation operation is pending.',
      ));
    }
    final completer = Completer<InputIsolationResult>();
    final request = ++_nextIsolationRequest;
    _pending = (request: request, result: completer);
    _send({
      'tag': InputCmd.releaseIsolation,
      'request': request,
      'timeoutMs': timeout.inMilliseconds,
      'generation': generation,
    });
    return _awaitIsolationResult(
      completer.future,
      request,
      timeout,
      cancelAcquireOnTimeout: false,
    );
  }

  /// Dropped unless the worker is running.
  void _send(Map<String, Object?> command) {
    if (_life case _Running(:final commands)) {
      _post(commands, command);
    }
  }

  void _post(SendPort port, Map<String, Object?> command) {
    port.send(command);
    _wake?.signal();
  }

  void _sendRawInput(bool enabled) =>
      _send({'tag': InputCmd.rawInput, 'enabled': enabled});

  /// Démarre l'isolate d'entrée et configure la communication bidirectionnelle.
  @override
  Future<void> start(List<Binding> bindings) async {
    if (_life is! _Unstarted) {
      throw StateError('Input service is single-use.');
    }
    if (!Platform.isLinux) {
      throw UnsupportedError('LinuxInputService requires Linux.');
    }
    final starting = _Starting();
    _life = starting;
    final recv = ReceivePort();
    _recv = recv;
    recv.listen(_onMessage);

    // Capture des erreurs fatales d'isolate pour éviter tout freeze infini du Completer
    final errorPort = ReceivePort();
    _errorPort = errorPort;
    errorPort.listen((dynamic errorData) {
      if (!starting.ready.isCompleted) {
        starting.ready.completeError(
          Exception('Input Isolate failed to start: $errorData'),
        );
      } else {
        _markIsolationFailed('Input isolate crashed: $errorData');
        _dispatchError('Input isolate crashed: $errorData');
      }
    });
    final exitPort = ReceivePort();
    _exitPort = exitPort;
    exitPort.listen((_) {
      _wake?.close();
      _wake = null;
      if (!_exited.isCompleted) _exited.complete();
      if (!starting.ready.isCompleted) {
        starting.ready.completeError(
            StateError('Input isolate exited before readiness.'));
      } else if (_life is! _Disposed) {
        _markIsolationFailed('Input isolate exited unexpectedly.');
        _dispatchError('Input isolate exited unexpectedly.');
      }
    });

    try {
      final wake = _wake = WakeSignal();
      await Future.wait<void>([
        Isolate.spawn(
          inputIsolateMain,
          (
            recv.sendPort,
            wake.fd,
            excludedDevicePatterns,
            excludeVirtualDevices,
          ),
          onError: errorPort.sendPort,
          onExit: exitPort.sendPort,
          debugName: 'evdev-input',
        ).then((isolate) {
          if (_life is _Disposed) {
            isolate.kill(priority: Isolate.immediate);
            _wake?.signal();
          } else {
            _isolate = isolate;
          }
        }),
        starting.ready.future,
      ], eagerError: true);
      if (_life is _Disposed) {
        throw StateError('Input service disposed during start.');
      }
      setBindings(bindings);
      if (_inputs.hasListener) _sendRawInput(true);
    } catch (e) {
      await dispose();
      rethrow;
    }
  }

  void _onMessage(dynamic raw) {
    if (_life is _Disposed || raw is! Map) return;

    switch (raw['tag']) {
      case InputMsg.ready:
        if (_life case _Starting(:final ready) when !ready.isCompleted) {
          _life = _Running(raw['port'] as SendPort);
          ready.complete();
        }

      case InputMsg.guide:
        try {
          final binding = Binding.decode(raw['binding'] as String);
          _guide.add(binding);
        } catch (e) {
          _dispatchError('Malformed Guide binding received from isolate: $e');
        }

      case InputMsg.learned:
        try {
          final binding = Binding.decode(raw['binding'] as String);
          _learned.add(binding);
        } catch (e) {
          _dispatchError('Malformed learned binding received: $e');
        }

      case InputMsg.devices:
        final rawList = raw['list'] as List;
        final list = List<InputDeviceInfo>.generate(
          rawList.length,
          (i) {
            final m = rawList[i] as Map;
            final statusName = m['status'] as String?;
            final status = InputDeviceStatus.values.firstWhere(
              (value) => value.name == statusName,
              orElse: () => InputDeviceStatus.connected,
            );
            final originName = m['origin'] as String?;
            final origin = InputDeviceOrigin.values.firstWhere(
              (value) => value.name == originName,
              orElse: () => InputDeviceOrigin.external,
            );
            return InputDeviceInfo(
              eventPath: m['path'] as String,
              name: m['name'] as String,
              isGamepad: m['pad'] as bool,
              status: status,
              origin: origin,
              error: m['error'] as String?,
            );
          },
          growable: false,
        );

        _currentDevices = List.unmodifiable(list);
        _devices.add(_currentDevices);

      case InputMsg.key:
        // Supporte la transmission directe d'objet NavKey (O(1)) ou de String par fallback
        final keyData = raw['nav'];
        final NavKey nav;
        if (keyData is NavKey) {
          nav = keyData;
        } else {
          nav = NavKey.values.byName(keyData as String);
        }
        _nav.add(NavEvent(nav, pressed: raw['pressed'] as bool));

      case InputMsg.input:
        final timestamp = raw['timestamp'] as int?;
        _inputs.add(DeviceInputEvent(
          eventPath: raw['path'] as String,
          event: InputEvent(
            raw['type'] as int,
            raw['code'] as int,
            raw['value'] as int,
          ),
          timestamp: timestamp == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(timestamp),
        ));

      case InputMsg.activity:
        _activity.add(null);

      case InputMsg.error:
        _dispatch(raw['error'] as InputError);

      case InputMsg.isolationStatus:
        final statusRequest = raw['request'] as int?;
        if (statusRequest != null && statusRequest != _pending?.request) {
          break;
        }
        final state = InputIsolationState.values.byName(raw['state'] as String);
        _logIsolation(
            state, raw['generation'] as int?, raw['message'] as String?);
        _isolationState = state;
        _isolationGeneration =
            raw['generation'] as int? ?? _isolationGeneration;
        _isolation.add(InputIsolationStatus(
          state: state,
          generation: _isolationGeneration,
          message: raw['message'] as String?,
          devices: _currentDevices,
        ));

      case InputMsg.isolationResult:
        final request = raw['request'] as int?;
        final pending = _pending;
        if (pending == null || request != pending.request) {
          // A response can arrive after the caller timed out. It belongs to
          // the old generation and must not complete a later operation.
          break;
        }
        final code =
            InputIsolationResultCode.values.byName(raw['code'] as String);
        final state = InputIsolationState.values.byName(raw['state'] as String);
        _log.info(
          'isolation request $request -> ${code.name} (state ${state.name}, '
          'generation ${raw['generation']}'
          '${raw['message'] == null ? '' : ', ${raw['message']}'})',
        );
        _logIsolation(state, raw['generation'] as int?, null);
        _isolationState = state;
        _isolationGeneration =
            raw['generation'] as int? ?? _isolationGeneration;
        _pending = null;
        pending.result.complete(InputIsolationResult(
          code: code,
          state: state,
          generation: _isolationGeneration,
          message: raw['message'] as String?,
        ));
    }
  }

  void _logIsolation(
      InputIsolationState state, int? generation, String? message) {
    if (state == _isolationState) return;
    _log.info(
      'input isolation ${_isolationState.name} -> ${state.name} '
      '(generation ${generation ?? _isolationGeneration})'
      '${message == null ? '' : ': $message'}',
    );
  }

  void _markIsolationFailed(String message) {
    _log.warning('input isolation failed: $message');
    _isolationState = InputIsolationState.failed;
    _isolation.add(InputIsolationStatus(
      state: _isolationState,
      generation: _isolationGeneration,
      message: message,
      devices: _currentDevices,
    ));
    final pending = _pending;
    _pending = null;
    pending?.result.complete(InputIsolationResult(
      code: InputIsolationResultCode.failed,
      state: _isolationState,
      generation: _isolationGeneration,
      message: message,
    ));
  }

  /// Severity and wording are the application's call.
  void _dispatch(InputError error) {
    _log.fine(error.message);
    _errors.add(error);
  }

  void _dispatchError(String message) => _dispatch(InputBackendError(message));

  @override
  void setBindings(List<Binding> bindings) {
    _send({
      'tag': InputCmd.setBindings,
      'bindings': bindings.map((b) => b.encode()).toList(growable: false),
    });
  }

  /// Passe en mode écoute pour capturer le prochain appui.
  @override
  bool get canLearn => true;
  @override
  void learnNext() => _send({'tag': InputCmd.learn});
  @override
  void cancelLearn() => _send({'tag': InputCmd.cancelLearn});

  /// Force un rafraîchissement immédiat des périphériques.
  @override
  void rescan() => _send({'tag': InputCmd.rescan});

  /// Ferme proprement l'isolate et libère tous les StreamControllers.
  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    final life = _life;
    _life = const _Disposed();
    if (life case _Starting(:final ready) when !ready.isCompleted) {
      ready.completeError(StateError('Input service disposed during start.'));
    }
    final pending = _pending;
    _pending = null;
    pending?.result.complete(const InputIsolationResult(
      code: InputIsolationResultCode.failed,
      state: InputIsolationState.failed,
      generation: 0,
      message: 'Input service was disposed.',
    ));

    if (life case _Running(:final commands)) {
      try {
        _post(commands, {'tag': InputCmd.shutdown});
      } catch (error) {
        _log.fine('input worker not told to stop: $error');
      }
      // Let the worker release its evdev descriptors and malloc buffers first.
      if (_isolate != null) {
        await _exited.future
            .timeout(const Duration(seconds: 1), onTimeout: () {});
      }
    }
    _isolate?.kill(priority: Isolate.immediate);
    // A kill only takes effect once the isolate is awake.
    _wake?.signal();
    _isolate = null;
    _recv?.close();
    _errorPort?.close();
    _exitPort?.close();

    await Future.wait([
      _guide.close(),
      _learned.close(),
      _devices.close(),
      _inputs.close(),
      _nav.close(),
      _activity.close(),
      _errors.close(),
      _isolation.close(),
    ]);
  }
}
