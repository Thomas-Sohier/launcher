// InputService adossé à InputPlumber : entrées par signaux D-Bus, isolation
// par `InterceptMode` au lieu d'un grab evdev. La source D-Bus est injectée.

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:logging/logging.dart';

import 'inputplumber_action.dart';
import 'inputplumber_source.dart';

final _log = Logger('input');

class InputPlumberInputService implements InputService, InputForegroundAware {
  InputPlumberInputService({
    required InputPlumberSource source,
    PassiveKeySource? passiveKeys,
    this.passActivation = const InterceptActivation(
      ['Gamepad:Button:Guide'],
      'Gamepad:Button:Guide',
    ),
    this.targetDevices = const ['xb360', 'keyboard', 'mouse'],
  })  : _source = source,
        _passive = passiveKeys;

  final InputPlumberSource _source;

  /// Touches lues hors InputPlumber, sans les capter : volume, et le Guide de
  /// la manette virtuelle traduit en [NavKey.quickMenu]. En mode `pass`, le
  /// vrai Guide est capté par l'activation et n'atteint jamais la manette
  /// virtuelle : un Guide qui y arrive est le bouton Legion droit, que la
  /// cible Xbox 360 traduit en Guide + A.
  final PassiveKeySource? _passive;
  StreamSubscription<NavEvent>? _passiveSub;

  /// Activation posée en mode `pass` (pendant une application) : seule cette
  /// pression est captée, le reste va au jeu. InputPlumber n'en garde qu'une
  /// (`SetInterceptActivation` remplace la précédente) : c'est le Guide, qui
  /// ouvre le menu de pause.
  final InterceptActivation passActivation;

  /// Périphériques virtuels posés au démarrage. Sans le client Steam, la
  /// manette `deck-uhid` (choisie par OpenGamepadUI) n'est lisible par
  /// aucune application : une manette Xbox 360 l'est par toutes. C'est aussi
  /// elle qui traduit le bouton Legion droit en Guide + A ([PassiveKeySource]).
  final List<String> targetDevices;

  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  final _inputs = StreamController<DeviceInputEvent>.broadcast();
  final _nav = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final _isolation = StreamController<InputIsolationStatus>.broadcast();

  StreamSubscription<InputPlumberEvent>? _sub;
  List<Binding> _bindings = const [];
  List<InputDeviceInfo> _currentDevices = const [];
  InputIsolationState _isolationState = InputIsolationState.released;
  int _generation = 0;
  bool _started = false;
  bool _disposed = false;
  bool _appForeground = false;
  bool _isolated = false;
  int? _initialMode;
  int? _appliedMode;
  Future<void>? _disposal;
  Future<void> _modeQueue = Future.value();

  @override
  List<InputDeviceInfo> get currentDevices => _currentDevices;
  @override
  Stream<Binding> get onGuide => _guide.stream;
  @override
  Stream<Binding> get onLearned => _learned.stream;
  @override
  Stream<List<InputDeviceInfo>> get onDevices => _devices.stream;
  @override
  Stream<DeviceInputEvent> get onInput => _inputs.stream;
  @override
  Stream<NavEvent> get onKey => _nav.stream;
  @override
  Stream<void> get onActivity => _activity.stream;
  @override
  Stream<String> get onError => _errors.stream;
  @override
  Stream<InputIsolationStatus> get onIsolation => _isolation.stream;
  @override
  InputIsolationState get isolationState => _isolationState;

  /// Mode actuellement posé (pour les tests et le diagnostic).
  int? get appliedMode => _appliedMode;

  @override
  InputIsolationCapabilities get isolationCapabilities =>
      const InputIsolationCapabilities(
        evdevGrab: true,
        neutralState: true,
        hotplugReacquisition: true,
        continuousHotplugCoverage: true,
        limitation: 'Isolation par InterceptMode InputPlumber (pas de grab).',
      );

  @override
  Future<void> start(List<Binding> bindings) async {
    if (_disposed || _started) throw StateError('Input service is single-use.');
    _started = true;
    _bindings = List.unmodifiable(bindings);
    try {
      _initialMode = await _source.readInterceptMode();
      _log.info('InputPlumber started, initial intercept mode $_initialMode');
    } on Object catch (e) {
      _log.warning('InputPlumber: cannot read intercept mode', e);
      _errors.add('InputPlumber: $e');
    }
    final name = await _safeName();
    if (name != null) {
      _currentDevices = [
        InputDeviceInfo(
          eventPath: 'inputplumber:CompositeDevice0',
          name: name,
          isGamepad: true,
        ),
      ];
      _devices.add(_currentDevices);
    }
    try {
      await _source.setTargetDevices(targetDevices);
    } on Object catch (e) {
      _errors.add('InputPlumber: $e');
    }
    _sub = _source.events.listen(_onEvent, onError: _onSourceError);
    _passiveSub = _passive?.events.listen(_onPassive, onError: _onSourceError);
    try {
      await _applyMode();
    } on Object catch (e) {
      _errors.add('InputPlumber: $e');
    }
  }

  Future<String?> _safeName() async {
    try {
      return await _source.deviceName();
    } on Object {
      return null;
    }
  }

  void _onSourceError(Object error) {
    _log.warning('InputPlumber source error', error);
    _errors.add('InputPlumber: $error');
  }

  void _onEvent(InputPlumberEvent event) {
    final translation = translateInputPlumberAction(event.action);
    if (translation == null) return;
    final pressed = event.value > 0.5;
    _activity.add(null);
    switch (translation) {
      case NavTranslation(:final key):
        _nav.add(NavEvent(key, pressed));
      case GuideTranslation():
        if (pressed) {
          _guide.add(
              _bindings.isNotEmpty ? _bindings.first : Binding.defaultGuide);
        }
    }
  }

  void _onPassive(NavEvent event) {
    if (event.key == NavKey.quickMenu && !(_appForeground && !_isolated)) {
      return;
    }
    _activity.add(null);
    _nav.add(event);
  }

  // --- Mode d'interception ---------------------------------------------------

  int get _wantedMode =>
      _appForeground && !_isolated ? InterceptMode.pass : InterceptMode.always;

  Future<void> _applyMode() {
    // Sérialise : deux changements rapides ne se croisent pas sur le bus.
    final next = _modeQueue.catchError((Object _) {}).then((_) => _applyNow());
    _modeQueue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _applyNow() async {
    if (_disposed && _initialMode == null) return;
    final mode = _wantedMode;
    try {
      if (mode == InterceptMode.pass) {
        await _source.setInterceptActivation(passActivation);
      }
      if (_appliedMode != mode) {
        await _source.setInterceptMode(mode);
        _log.info(
          'InputPlumber intercept mode ${_appliedMode ?? _initialMode} -> $mode '
          '(foreground=$_appForeground, isolated=$_isolated)',
        );
      }
      _appliedMode = mode;
    } on Object catch (e) {
      _log.warning('InputPlumber intercept mode $mode failed', e);
      throw InputPlumberException('$e');
    }
  }

  @override
  Future<void> setApplicationForeground(bool foreground) async {
    if (_disposed || !_started || _appForeground == foreground) return;
    _appForeground = foreground;
    try {
      await _applyMode();
    } on Object catch (e) {
      _errors.add('InputPlumber: $e');
    }
  }

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (!_started || _disposed) return _notStarted();
    _isolated = true;
    _isolationState = InputIsolationState.acquiring;
    _log.info('InputPlumber isolation: acquiring');
    try {
      await _applyMode().timeout(timeout);
    } on Object catch (e) {
      _isolated = false;
      return _fail(
        e is TimeoutException
            ? InputIsolationResultCode.timeout
            : InputIsolationResultCode.failed,
        '$e',
      );
    }
    _generation++;
    _log.info('InputPlumber isolation acquired (generation $_generation)');
    _isolationState = InputIsolationState.acquired;
    _emit(InputIsolationState.acquired);
    return InputIsolationResult(
      code: InputIsolationResultCode.acquired,
      state: _isolationState,
      generation: _generation,
    );
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    if (!_started || _disposed) return _notStarted();
    if (generation != null && generation != _generation) {
      return InputIsolationResult(
        code: InputIsolationResultCode.staleGeneration,
        state: _isolationState,
        generation: _generation,
      );
    }
    _isolated = false;
    try {
      await _applyMode().timeout(timeout);
    } on Object catch (e) {
      _isolated = true;
      return _fail(
        e is TimeoutException
            ? InputIsolationResultCode.timeout
            : InputIsolationResultCode.failed,
        '$e',
      );
    }
    _log.info('InputPlumber isolation released (generation $_generation)');
    _isolationState = InputIsolationState.released;
    _emit(InputIsolationState.released);
    return InputIsolationResult(
      code: InputIsolationResultCode.released,
      state: _isolationState,
      generation: _generation,
    );
  }

  InputIsolationResult _notStarted() => const InputIsolationResult(
        code: InputIsolationResultCode.notStarted,
        state: InputIsolationState.failed,
        generation: 0,
        message: 'InputPlumber input service is not active.',
      );

  InputIsolationResult _fail(InputIsolationResultCode code, String message) {
    _log.warning('InputPlumber isolation failed (${code.name}): $message');
    _isolationState =
        _isolated ? InputIsolationState.acquired : InputIsolationState.failed;
    _emit(InputIsolationState.failed, message: message);
    return InputIsolationResult(
      code: code,
      state: InputIsolationState.failed,
      generation: _generation,
      message: message,
    );
  }

  void _emit(InputIsolationState state, {String? message}) {
    if (_isolation.isClosed) return;
    _isolation.add(
      InputIsolationStatus(
        state: state,
        generation: _generation,
        message: message,
        devices: _currentDevices,
      ),
    );
  }

  // --- Reste du contrat ------------------------------------------------------

  @override
  void setBindings(List<Binding> bindings) {
    _bindings = List.unmodifiable(bindings);
  }

  @override
  bool get canLearn => false;

  @override
  void learnNext() => _errors.add(
        'Button learning is not available with InputPlumber.',
      );

  @override
  void cancelLearn() {}

  @override
  void rescan() => _devices.add(_currentDevices);

  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    final restore = _initialMode;
    _disposed = true;
    await _sub?.cancel();
    await _passiveSub?.cancel();
    await _passive?.close();
    await _modeQueue.catchError((Object _) {});
    if (_started && restore != null) {
      try {
        await _source.setInterceptMode(restore);
        _appliedMode = restore;
      } on Object {
        // Le service est peut-être déjà parti : rien à restaurer.
      }
    }
    try {
      await _source.close();
    } on Object {
      // Ignoré.
    }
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
