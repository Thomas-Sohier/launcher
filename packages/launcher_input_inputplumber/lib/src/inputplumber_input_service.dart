// InputService adossé à InputPlumber : entrées par signaux D-Bus, isolation
// par `InterceptMode` au lieu d'un grab evdev. La source D-Bus est injectée.

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/src/bounce_filter.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_action.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_profile.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';
import 'package:logging/logging.dart';

final _log = Logger('input');

/// Minuterie injectable (les tests la déclenchent à la main).
typedef DelayedCall = Timer Function(Duration delay, void Function() call);

class InputPlumberInputService implements InputService, InputForegroundAware {
  InputPlumberInputService({
    required InputPlumberSource source,
    PassiveKeySource? passiveKeys,
    this.passActivation = const InterceptActivation(
      ['Gamepad:Button:Guide'],
      'Gamepad:Button:Guide',
    ),
    List<String> targetDevices = const ['xb360', 'keyboard', 'mouse'],
    this.settleDelay = const Duration(seconds: 1),
    this.retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ],
    DelayedCall delayed = Timer.new,
    Duration Function()? elapsed,
  })  : _source = source,
        _passive = passiveKeys,
        _targetDevices = List.unmodifiable(targetDevices),
        _delayed = delayed,
        _bounces = BounceFilter(elapsed);

  final InputPlumberSource _source;

  /// Touches lues hors InputPlumber, sans les capter (volume, alimentation).
  final PassiveKeySource? _passive;
  StreamSubscription<NavEvent>? _passiveSub;

  /// Activation posée en mode `pass` (pendant une application) : seule cette
  /// pression est captée, le reste va au jeu. InputPlumber n'en garde qu'une
  /// (`SetInterceptActivation` remplace la précédente) : c'est le Guide, qui
  /// ouvre le menu de pause.
  final InterceptActivation passActivation;

  /// Au retour du service : attente avant la première écriture, puis délai
  /// avant chaque relecture. Autant d'écritures au plus que de [retryDelays].
  final Duration settleDelay;
  final List<Duration> retryDelays;
  final DelayedCall _delayed;

  /// Commun aux signaux D-Bus et aux touches passives : un même appui peut
  /// commencer d'un côté et rebondir de l'autre.
  final BounceFilter _bounces;

  /// Périphériques virtuels posés au démarrage et à chaque retour. Sans le client Steam, la
  /// manette `deck-uhid` (choisie par OpenGamepadUI) n'est lisible par
  /// aucune application : une manette Xbox 360 l'est par toutes.
  List<String> _targetDevices;
  List<String> get targetDevices => _targetDevices;

  /// Type de manette virtuelle actuellement ciblé (ex. `xb360` ou `ds5`).
  String get currentTargetGamepad =>
      _targetDevices.isNotEmpty ? _targetDevices.first : 'xb360';

  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  final _inputs = StreamController<DeviceInputEvent>.broadcast();
  final _nav = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = InputErrorChannel();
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
  bool _activationApplied = false;
  int _modeRequestSeq = 0;
  String? _initialProfilePath;
  String? _baseProfileYaml;
  bool _hasBaseProfileYaml = false;
  Map<String, String> _paddleMappings = const {};
  InputPlumberGyroFallback? _gyroFallback;
  String? _patchedProfileYaml;
  bool _profileApplied = false;
  Future<void>? _disposal;
  Future<void> _modeQueue = Future.value();
  StreamSubscription<InputPlumberLink>? _linkSub;
  Timer? _restoreTimer;

  /// Prochain essai de remise en ordre du mode après une écriture en échec.
  Timer? _reconcileTimer;

  /// Réglages à reposer, et essais en cours pour le faire.
  bool _lost = false;
  bool _restoring = false;

  /// Périme les essais et les écritures antérieurs à une coupure.
  int _linkEpoch = 0;

  /// Touches de navigation enfoncées d'après les signaux D-Bus.
  final _held = <NavKey>{};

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
  Stream<InputError> get onError => _errors.stream;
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
    _linkSub = _source.link.listen(_onLink, onError: _onSourceError);
    try {
      _initialMode = await _source.readInterceptMode();
      _log.info('InputPlumber started, initial intercept mode $_initialMode');
    } on Object catch (e) {
      _log.warning('InputPlumber: cannot read intercept mode', e);
      _errors.report('InputPlumber: $e');
    }
    final name = await _safeName();
    if (name != null) {
      _currentDevices = [
        InputDeviceInfo(
          eventPath: 'inputplumber:CompositeDevice0',
          name: name,
          isGamepad: true,
          origin: InputDeviceOrigin.builtin,
          virtualTarget: currentTargetGamepad,
        ),
      ];
      _devices.add(_currentDevices);
    }
    await _loadLauncherProfile();
    try {
      await _source.setTargetDevices(_targetDevices);
    } on Object catch (e) {
      _errors.report('InputPlumber: $e');
    }
    _sub = _source.events.listen(_onEvent, onError: _onSourceError);
    _passiveSub = _passive?.events.listen(_onPassive, onError: _onSourceError);
    try {
      await _applyMode();
    } on Object catch (e) {
      _errors.report('InputPlumber: $e');
    }
  }

  Future<void> _loadLauncherProfile() async {
    try {
      _initialProfilePath = await _source.readProfilePath();
      final baseYaml = await _source.readProfileYaml();
      _baseProfileYaml = baseYaml;
      _hasBaseProfileYaml = true;
      _patchedProfileYaml = patchInputPlumberProfile(
        baseYaml,
        paddleMappings: _paddleMappings,
        gyroFallback: _gyroFallback,
      );
      await _source.loadProfileFromYaml(_patchedProfileYaml!);
      _profileApplied = true;
      _activationApplied = false;
    } on Object catch (e) {
      _profileApplied = false;
      _log.warning('InputPlumber: cannot apply launcher profile', e);
      _errors.report('InputPlumber: $e');
    }
  }

  /// Change le type de manette virtuelle exposée (ex. `xb360` ou `ds5`).
  /// Ne rappelle InputPlumber que si la cible change réellement.
  Future<void> setTargetGamepad(String target) async {
    final trimmed = target.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        target,
        'target',
        'Target gamepad must not be empty.',
      );
    }
    final nextTargets =
        List<String>.unmodifiable([trimmed, 'keyboard', 'mouse']);
    if (_sameList(_targetDevices, nextTargets)) return;
    _targetDevices = nextTargets;
    if (!_started || _disposed) return;
    try {
      await _source.setTargetDevices(_targetDevices);
      _updateVirtualTargetInfo();
    } on Object catch (e) {
      _errors.report('InputPlumber: $e');
      if (!_restoring) rethrow;
    }
  }

  void _updateVirtualTargetInfo() {
    if (_currentDevices.isEmpty || _devices.isClosed) return;
    _currentDevices = List.unmodifiable([
      for (final d in _currentDevices)
        if (d.origin == InputDeviceOrigin.builtin)
          d.copyWith(virtualTarget: currentTargetGamepad)
        else
          d,
    ]);
    _devices.add(_currentDevices);
  }

  /// Re-patche le profil à partir du YAML de base mis en cache avec
  /// [mappings] (palettes arrière -> boutons) puis recharge le profil.
  Future<void> setPaddleMappings(Map<String, String> mappings) async {
    // Valide tout de suite les entrées (lève ArgumentError si invalide).
    final validated = patchInputPlumberProfile(
      _hasBaseProfileYaml ? _baseProfileYaml : null,
      paddleMappings: mappings,
      gyroFallback: _gyroFallback,
    );
    _paddleMappings = Map<String, String>.unmodifiable(mappings);
    if (!_started || _disposed) return;
    try {
      final String patched;
      if (!_hasBaseProfileYaml) {
        _baseProfileYaml = await _source.readProfileYaml();
        _hasBaseProfileYaml = true;
        patched = patchInputPlumberProfile(
          _baseProfileYaml,
          paddleMappings: _paddleMappings,
          gyroFallback: _gyroFallback,
        );
      } else {
        patched = validated;
      }
      if (_profileApplied && _patchedProfileYaml == patched) return;
      _patchedProfileYaml = patched;
      await _source.loadProfileFromYaml(patched);
      _profileApplied = true;
      _activationApplied = false;
    } on Object catch (e) {
      _profileApplied = false;
      _errors.report('InputPlumber: $e');
      if (!_restoring) rethrow;
    }
  }

  /// Re-patche le profil à partir du YAML de base mis en cache avec
  /// [fallback] (gyro fallback vers souris ou stick droit, ou `null` pour
  /// le retirer) puis recharge le profil.
  Future<void> setGyroFallback(InputPlumberGyroFallback? fallback) async {
    // Valide tout de suite les entrées (lève ArgumentError si invalide).
    final validated = patchInputPlumberProfile(
      _hasBaseProfileYaml ? _baseProfileYaml : null,
      paddleMappings: _paddleMappings,
      gyroFallback: fallback,
    );
    _gyroFallback = fallback;
    if (!_started || _disposed) return;
    try {
      final String patched;
      if (!_hasBaseProfileYaml) {
        _baseProfileYaml = await _source.readProfileYaml();
        _hasBaseProfileYaml = true;
        patched = patchInputPlumberProfile(
          _baseProfileYaml,
          paddleMappings: _paddleMappings,
          gyroFallback: _gyroFallback,
        );
      } else {
        patched = validated;
      }
      if (_profileApplied && _patchedProfileYaml == patched) return;
      _patchedProfileYaml = patched;
      await _source.loadProfileFromYaml(patched);
      _profileApplied = true;
      _activationApplied = false;
    } on Object catch (e) {
      _profileApplied = false;
      _errors.report('InputPlumber: $e');
      if (!_restoring) rethrow;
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
    _errors.report('InputPlumber: $error');
  }

  void _onEvent(InputPlumberEvent event) {
    final translation = translateInputPlumberAction(event.action);
    if (translation == null) return;
    final pressed = event.value > 0.5;
    _activity.add(null);
    switch (translation) {
      case NavTranslation(:final key):
        if (_bounces.rejects(key, pressed: pressed)) return;
        pressed ? _held.add(key) : _held.remove(key);
        _nav.add(NavEvent(key, pressed: pressed));
      case GuideTranslation():
        if (_bounces.rejects(#guide, pressed: pressed)) return;
        if (pressed) {
          _guide.add(
              _bindings.isNotEmpty ? _bindings.first : Binding.defaultGuide);
        }
    }
  }

  void _onPassive(NavEvent event) {
    if (_bounces.rejects(event.key, pressed: event.pressed)) return;
    _activity.add(null);
    _nav.add(event);
  }

  // --- Coupure du service ----------------------------------------------------

  void _onLink(InputPlumberLink link) {
    if (_disposed) return;
    if (link == InputPlumberLink.changed && !_lost) {
      // A detached controller handle (e.g. Legion Go Joy-Con) dropped or
      // reconnected: release any held launcher keys so nothing stays stuck.
      _releaseHeld();
      return;
    }
    if (!_lost) {
      _lost = true;
      _log.warning('InputPlumber controller lost, waiting for its return');
    }
    _linkEpoch++;
    // La reprise reposera le mode elle-même.
    _reconcileTimer?.cancel();
    _appliedMode = null;
    _activationApplied = false;
    _profileApplied = false;
    _releaseHeld();
    _restoring = true;
    _restoreTimer?.cancel();
    _restoreTimer = null;
    if (link != InputPlumberLink.lost) _schedule(settleDelay, 0);
  }

  /// Le relâchement ne viendra plus : sans lui, la direction se répète.
  void _releaseHeld() {
    final held = [..._held];
    _held.clear();
    for (final key in held) {
      _nav.add(NavEvent(key, pressed: false));
    }
  }

  void _schedule(Duration delay, int attempt) {
    final epoch = _linkEpoch;
    _restoreTimer = _delayed(delay, () => _restore(epoch, attempt));
  }

  /// Essai [attempt] : relit ce que l'essai précédent a posé, sinon (re)pose
  /// les cibles et le mode voulu par l'état courant.
  Future<void> _restore(int epoch, int attempt) async {
    bool stale() => _disposed || epoch != _linkEpoch;
    if (stale()) return;
    try {
      await _source.refresh();
      if (stale()) return;
      if (attempt > 0) {
        await _modeQueue;
        final targets = await _source.readTargetDevices();
        final mode = await _source.readInterceptMode();
        if (stale()) return;
        // En `pass`, InputPlumber passe lui-même à `always` sur le Guide.
        final modeOk = mode == _wantedMode ||
            (_wantedMode == InterceptMode.pass && mode == InterceptMode.always);
        if (_profileApplied &&
            modeOk &&
            (targets == null || _hasTargets(targets))) {
          _appliedMode = mode;
          _lost = _restoring = false;
          _log.info('InputPlumber controller restored, intercept mode $mode');
          return;
        }
      }
      if (attempt < retryDelays.length) {
        final targets = await _source.readTargetDevices();
        if (stale()) return;
        // `SetTargetDevices` recrée les manettes : seulement si nécessaire.
        if (targets == null || !_hasTargets(targets)) {
          await _source.setTargetDevices(_targetDevices);
          if (stale()) return;
        }
        if (!_profileApplied) {
          if (!_hasBaseProfileYaml) {
            _baseProfileYaml = await _source.readProfileYaml();
            if (stale()) return;
            _hasBaseProfileYaml = true;
          }
          final patched = _patchedProfileYaml ??
              patchInputPlumberProfile(
                _baseProfileYaml,
                paddleMappings: _paddleMappings,
                gyroFallback: _gyroFallback,
              );
          if (stale()) return;
          _patchedProfileYaml = patched;
          await _source.loadProfileFromYaml(patched);
          if (stale()) return;
          _profileApplied = true;
          _activationApplied = false;
        }
        _appliedMode = null;
        await _applyMode();
      }
    } on Object catch (e) {
      _log.fine('InputPlumber restore attempt $attempt failed: $e');
    }
    if (stale()) return;
    if (attempt < retryDelays.length) {
      _schedule(retryDelays[attempt], attempt + 1);
    } else {
      // Reste perdu : le prochain signal relance les essais.
      _restoring = false;
      _log.warning('InputPlumber controller not restored, giving up');
      _errors.report('InputPlumber: the controller could not be restored');
    }
  }

  bool _hasTargets(List<String> types) =>
      types.toSet().containsAll(_targetDevices);

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // --- Mode d'interception ---------------------------------------------------

  int get _wantedMode =>
      _appForeground && !_isolated ? InterceptMode.pass : InterceptMode.always;

  Future<void> _applyMode() {
    // Sérialise et coalesce : si une demande plus récente arrive pendant
    // qu'un appel D-Bus précédent attend, les demandes intermédiaires obsolètes
    // sont sautées au lieu d'empiler des timeouts sur le bus.
    final seq = ++_modeRequestSeq;
    final next =
        _modeQueue.catchError((Object _) {}).then((_) => _applyNow(seq));
    _modeQueue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _applyNow(int seq) async {
    if (_disposed && _initialMode == null) return;
    if (seq != _modeRequestSeq) return;
    final mode = _wantedMode;
    final epoch = _linkEpoch;
    try {
      if (mode == InterceptMode.pass && !_activationApplied) {
        await _source.setInterceptActivation(passActivation);
        if (epoch == _linkEpoch) _activationApplied = true;
      }
      if (seq != _modeRequestSeq) return;
      if (_appliedMode != mode) {
        await _source.setInterceptMode(mode);
        _log.info(
          'InputPlumber intercept mode ${_appliedMode ?? _initialMode} -> $mode '
          '(foreground=$_appForeground, isolated=$_isolated)',
        );
      }
      // Une coupure pendant l'écriture : le service ne l'a pas forcément.
      if (epoch == _linkEpoch) _appliedMode = mode;
    } on Object catch (e) {
      if (epoch == _linkEpoch) _appliedMode = null;
      if (!_restoring) {
        _log.warning('InputPlumber intercept mode $mode failed', e);
      }
      throw InputPlumberException('$e');
    }
  }

  /// Après un échec, le mode réel est inconnu : l'appel a pu expirer et
  /// aboutir quand même. Repose le mode voulu, avec quelques essais tant
  /// qu'aucune demande plus récente n'a pris le relais.
  void _reconcileMode([int attempt = 0]) {
    // Coupé, c'est la reprise du service qui repose le mode.
    if (_disposed || _lost) return;
    _reconcileTimer?.cancel();
    _appliedMode = null;
    final epoch = _linkEpoch;
    final applied = _applyMode();
    final seq = _modeRequestSeq;
    bool stale() => _disposed || epoch != _linkEpoch || seq != _modeRequestSeq;
    unawaited(
      applied.then(
        (_) {},
        onError: (Object e) {
          if (stale()) return;
          if (attempt >= retryDelays.length) {
            _errors.report('InputPlumber: $e');
            return;
          }
          _reconcileTimer = _delayed(retryDelays[attempt], () {
            if (!stale()) _reconcileMode(attempt + 1);
          });
        },
      ),
    );
  }

  @override
  Future<void> setApplicationForeground({required bool foreground}) async {
    if (_disposed || !_started || _appForeground == foreground) return;
    _appForeground = foreground;
    try {
      await _applyMode();
    } on Object catch (e) {
      // Pendant une coupure, le retour repose cet état.
      if (!_restoring) _errors.report('InputPlumber: $e');
      _reconcileMode();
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
      _reconcileMode();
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
      _reconcileMode();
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
  void learnNext() => _errors.report(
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
    final restoreProfile = _initialProfilePath;
    _disposed = true;
    _restoreTimer?.cancel();
    _reconcileTimer?.cancel();
    await _linkSub?.cancel();
    await _sub?.cancel();
    await _passiveSub?.cancel();
    await _passive?.close();
    await _modeQueue.catchError((Object _) {});
    if (_started && restoreProfile != null) {
      try {
        await _source.loadProfilePath(restoreProfile);
      } on Object {
        // Le service est peut-être déjà parti : rien à restaurer.
      }
    }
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
