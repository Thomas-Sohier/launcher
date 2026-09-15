// Layer 1 — InputService facade (Annexe B, `input_service.dart`).
//
// Main-isolate front door to the evdev subsystem. Spawns the input isolate,
// exposes broadcast streams (onGuide, onLearned, onDevices, onKey, onActivity)
// and forwards commands (bindings, learning mode, rescan). Everything above
// this layer (UI, AppController) depends only on these streams — never on FFI.

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';

import 'input_isolate.dart';

class LinuxInputService implements InputService {
  LinuxInputService();

  Isolate? _isolate;
  SendPort? _cmd;
  ReceivePort? _recv;
  ReceivePort? _errorPort;
  ReceivePort? _exitPort;
  final _exited = Completer<void>();
  Future<void>? _disposal;
  bool _startRequested = false;

  bool _isDisposed = false;

  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  final _inputs = StreamController<DeviceInputEvent>.broadcast();
  final _nav = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = StreamController<String>.broadcast();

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
  Stream<String> get onError => _errors.stream;

  final Completer<void> _started = Completer<void>();

  /// Démarre l'isolate d'entrée et configure la communication bidirectionnelle.
  @override
  Future<void> start(List<Binding> bindings) async {
    if (_isDisposed || _startRequested) {
      throw StateError('Input service is single-use.');
    }
    if (!Platform.isLinux) {
      throw UnsupportedError('LinuxInputService requires Linux.');
    }
    _startRequested = true;
    final recv = ReceivePort();
    _recv = recv;
    recv.listen(_onMessage);

    // Capture des erreurs fatales d'isolate pour éviter tout freeze infini du Completer
    final errorPort = ReceivePort();
    _errorPort = errorPort;
    errorPort.listen((dynamic errorData) {
      if (!_started.isCompleted) {
        _started.completeError(
          Exception('Input Isolate failed to start: $errorData'),
        );
      } else {
        _dispatchError('Input isolate crashed: $errorData');
      }
    });
    final exitPort = ReceivePort();
    _exitPort = exitPort;
    exitPort.listen((_) {
      if (!_exited.isCompleted) _exited.complete();
      if (!_started.isCompleted) {
        _started.completeError(
            StateError('Input isolate exited before readiness.'));
      } else if (!_isDisposed) {
        _dispatchError('Input isolate exited unexpectedly.');
      }
    });

    try {
      await Future.wait<void>([
        Isolate.spawn(
          inputIsolateMain,
          recv.sendPort,
          onError: errorPort.sendPort,
          onExit: exitPort.sendPort,
          debugName: 'evdev-input',
        ).then((isolate) {
          if (_isDisposed) {
            isolate.kill(priority: Isolate.immediate);
          } else {
            _isolate = isolate;
          }
        }),
        _started.future,
      ], eagerError: true);
      if (_isDisposed) throw StateError('Input service disposed during start.');
      setBindings(bindings);
    } catch (e) {
      await dispose();
      rethrow;
    }
  }

  void _onMessage(dynamic raw) {
    if (_isDisposed || raw is! Map) return;

    switch (raw['tag']) {
      case InputMsg.ready:
        _cmd = raw['port'] as SendPort;
        if (!_started.isCompleted) _started.complete();
        break;

      case InputMsg.guide:
        try {
          final binding = Binding.decode(raw['binding'] as String);
          _guide.add(binding);
        } catch (e) {
          _dispatchError('Malformed Guide binding received from isolate: $e');
        }
        break;

      case InputMsg.learned:
        try {
          final binding = Binding.decode(raw['binding'] as String);
          _learned.add(binding);
        } catch (e) {
          _dispatchError('Malformed learned binding received: $e');
        }
        break;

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
            return InputDeviceInfo(
              eventPath: m['path'] as String,
              name: m['name'] as String,
              isGamepad: m['pad'] as bool,
              status: status,
              error: m['error'] as String?,
            );
          },
          growable: false,
        );

        _currentDevices = List.unmodifiable(list);
        _devices.add(_currentDevices);
        break;

      case InputMsg.key:
        // Supporte la transmission directe d'objet NavKey (O(1)) ou de String par fallback
        final keyData = raw['nav'];
        final NavKey nav;
        if (keyData is NavKey) {
          nav = keyData;
        } else {
          nav = NavKey.values.byName(keyData as String);
        }
        _nav.add(NavEvent(nav, raw['pressed'] as bool));
        break;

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
        break;

      case InputMsg.activity:
        _activity.add(null);
        break;

      case InputMsg.error:
        _dispatchError(raw['message'] as String);
        break;
    }
  }

  void _dispatchError(String msg) {
    developer.log(msg, name: 'InputService');
    if (!_errors.isClosed) _errors.add(msg);
  }

  @override
  void setBindings(List<Binding> bindings) {
    _cmd?.send({
      'tag': InputCmd.setBindings,
      'bindings': bindings.map((b) => b.encode()).toList(growable: false),
    });
  }

  /// Passe en mode écoute pour capturer le prochain appui.
  @override
  void learnNext() => _cmd?.send({'tag': InputCmd.learn});
  @override
  void cancelLearn() => _cmd?.send({'tag': InputCmd.cancelLearn});

  /// Force un rafraîchissement immédiat des périphériques.
  @override
  void rescan() => _cmd?.send({'tag': InputCmd.rescan});

  /// Ferme proprement l'isolate et libère tous les StreamControllers.
  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    if (_startRequested && !_started.isCompleted) {
      _started
          .completeError(StateError('Input service disposed during start.'));
    }

    try {
      _cmd?.send({'tag': InputCmd.shutdown});
    } catch (_) {}

    // Let the worker release its evdev descriptors and malloc buffers first.
    if (_isolate != null && _cmd != null) {
      await _exited.future
          .timeout(const Duration(seconds: 1), onTimeout: () {});
    }
    _isolate?.kill(priority: Isolate.immediate);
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
    ]);
  }
}
