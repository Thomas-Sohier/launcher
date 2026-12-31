// InputService adossé à InputPlumber : entrées par signaux D-Bus, isolation
// par `InterceptMode` au lieu d'un grab evdev. La source D-Bus est injectée.

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_inputplumber/src/bounce_filter.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_action.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_profile.dart';
import 'package:launcher_input_inputplumber/src/inputplumber_source.dart';
import 'package:launcher_input_inputplumber/src/service_state.dart';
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
  final _isolationEvents = StreamController<InputIsolationStatus>.broadcast();

  StreamSubscription<InputPlumberEvent>? _sub;
  StreamSubscription<InputPlumberLink>? _linkSub;
  List<Binding> _bindings = const [];
  List<InputDeviceInfo> _currentDevices = const [];

  ServiceLife _life = const ServiceNotStarted();
  ServiceLink _link = LinkConnected();
  ServiceSettings _settings = ServiceSettings();
  Isolation _isolation = const IsolationReleased();
  int _generation = 0;
  bool _appForeground = false;

  /// Réglages d'origine, rendus au dispose.
  int? _initialMode;
  String? _initialProfilePath;

  BaseProfile _baseProfile = const BaseProfileUnread();
  Map<String, String> _paddleMappings = const {};
  InputPlumberGyroFallback? _gyroFallback;
  bool _keyboardNav = false;

  int _modeRequestSeq = 0;
  Future<void> _modeQueue = Future.value();
  Future<void>? _resetInFlight;

  /// Prochain essai de remise en ordre du mode après une écriture en échec.
  Timer? _reconcileTimer;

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
  Stream<InputIsolationStatus> get onIsolation => _isolationEvents.stream;
  @override
  InputIsolationState get isolationState => _isolation.published;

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
    if (_life is! ServiceNotStarted) {
      throw StateError('Input service is single-use.');
    }
    _life = const ServiceRunning();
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
      final existing = await _source.readTargetDevices();
      if (existing != null && _hasTargets(existing)) {
        _settings.targets = _targetDevices;
      } else {
        await _writeTargets();
      }
    } on Object catch (e) {
      _errors.report('InputPlumber: $e');
    }
    _sub = _source.events.listen(_onEvent, onError: _onSourceError);
    _passiveSub = _passive?.events.listen(_onPassive, onError: _onSourceError);
    try {
      await _applyMode();
    } on Object catch (e) {
      _errors.report('InputPlumber: $e');
      _reconcileMode();
    }
  }

  Future<void> _loadLauncherProfile() async {
    // Pris avant les appels : après une coupure, leur issue ne dit plus rien
    // du service redémarré.
    final settings = _settings;
    try {
      _initialProfilePath = await _source.readProfilePath();
      final base = BaseProfileRead(await _source.readProfileYaml());
      _baseProfile = base;
      await _source.loadProfileFromYaml(_patched(base));
      settings
        ..profileLoaded = true
        ..activationSet = false;
    } on Object catch (e) {
      settings.profileLoaded = false;
      _log.warning('InputPlumber: cannot apply launcher profile', e);
      _errors.report('InputPlumber: $e');
    }
  }

  /// Le profil d'origine avec les palettes, le gyro et la navigation clavier
  /// courants.
  String _patched(BaseProfileRead base) => patchInputPlumberProfile(
        base.yaml,
        paddleMappings: _paddleMappings,
        gyroFallback: _gyroFallback,
        keyboardNav: _keyboardNav,
      );

  /// Change le type de manette virtuelle exposée (ex. `xb360` ou `ds5`).
  /// Ne rappelle InputPlumber que s'il n'a pas déjà reçu cette cible.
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
    _targetDevices = nextTargets;
    if (_life is! ServiceRunning) return;
    final written = _settings.targets;
    if (written != null && _sameList(written, nextTargets)) return;
    try {
      await _writeTargets();
      _updateVirtualTargetInfo();
    } on Object catch (e) {
      _errors.report('InputPlumber: $e');
      if (!_link.recovering) rethrow;
    }
  }

  /// Note la cible dès l'envoi, pour ne pas recréer les manettes sur une
  /// demande identique faite pendant l'appel.
  Future<void> _writeTargets() async {
    final settings = _settings;
    final targets = _targetDevices;
    settings.targets = targets;
    try {
      await _source.setTargetDevices(targets);
    } on Object {
      settings.targets = null;
      rethrow;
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

  /// Remplace les palettes arrière (palette -> bouton) et recharge le profil.
  Future<void> setPaddleMappings(Map<String, String> mappings) =>
      _updateProfile(Map.unmodifiable(mappings), _gyroFallback, _keyboardNav);

  /// Remplace le gyro fallback (vers la souris ou le stick droit, `null` pour
  /// le retirer) et recharge le profil.
  Future<void> setGyroFallback(InputPlumberGyroFallback? fallback) =>
      _updateProfile(_paddleMappings, fallback, _keyboardNav);

  /// Active ou désactive le profil de navigation clavier (croix et stick
  /// gauche -> flèches, A -> Entrée, B -> Échap) et recharge le profil.
  // ignore: avoid_positional_boolean_parameters
  Future<void> setKeyboardNav(bool enabled) =>
      _updateProfile(_paddleMappings, _gyroFallback, enabled);

  /// Re-patche le profil d'origine et le recharge, sauf si le service l'a
  /// déjà tel quel.
  Future<void> _updateProfile(
    Map<String, String> paddleMappings,
    InputPlumberGyroFallback? gyroFallback,
    bool keyboardNav,
  ) async {
    final previous = switch (_baseProfile) {
      final BaseProfileRead base => _patched(base),
      BaseProfileUnread() => null,
    };
    // Valide tout de suite les entrées (lève ArgumentError si invalide).
    patchInputPlumberProfile(
      switch (_baseProfile) {
        BaseProfileRead(:final yaml) => yaml,
        BaseProfileUnread() => null,
      },
      paddleMappings: paddleMappings,
      gyroFallback: gyroFallback,
      keyboardNav: keyboardNav,
    );
    _paddleMappings = paddleMappings;
    _gyroFallback = gyroFallback;
    _keyboardNav = keyboardNav;
    if (_life is! ServiceRunning) return;
    // Voir [_loadLauncherProfile].
    final settings = _settings;
    try {
      final base = switch (_baseProfile) {
        final BaseProfileRead read => read,
        BaseProfileUnread() => BaseProfileRead(await _source.readProfileYaml()),
      };
      _baseProfile = base;
      final patched = _patched(base);
      if (_settings.profileLoaded && previous == patched) return;
      await _source.loadProfileFromYaml(patched);
      settings
        ..profileLoaded = true
        ..activationSet = false;
    } on Object catch (e) {
      settings.profileLoaded = false;
      _errors.report('InputPlumber: $e');
      if (!_link.recovering) rethrow;
      return;
    }
    if (identical(settings, _settings) && _wantedMode == InterceptMode.pass) {
      try {
        await _applyMode();
      } on Object catch (e) {
        _errors.report('InputPlumber: $e');
        _reconcileMode();
        if (!_link.recovering) rethrow;
      }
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

  void _onLink(InputPlumberLink signal) {
    if (_life is ServiceDisposed) return;
    switch (_link) {
      case LinkConnected():
        // A detached controller handle (e.g. Legion Go Joy-Con) dropped or
        // reconnected: release any held launcher keys so nothing stays stuck.
        if (signal == InputPlumberLink.changed) return _releaseHeld();
        _log.warning('InputPlumber controller lost, waiting for its return');
      case LinkRestoring(:final timer):
        timer.cancel();
      case LinkAwaitingSignal() || LinkAbandoned():
        break;
    }
    // La reprise reposera le mode elle-même.
    _reconcileTimer?.cancel();
    _settings = ServiceSettings();
    _releaseHeld();
    if (signal == InputPlumberLink.lost) {
      _link = LinkAwaitingSignal();
    } else {
      _scheduleRestore(settleDelay, 0);
    }
  }

  /// Le relâchement ne viendra plus : sans lui, la direction se répète.
  void _releaseHeld() {
    final held = [..._held];
    _held.clear();
    for (final key in held) {
      _nav.add(NavEvent(key, pressed: false));
    }
  }

  void _scheduleRestore(Duration delay, int attempt) {
    late final LinkRestoring restoring;
    restoring = LinkRestoring(
      attempt,
      _delayed(delay, () => _restore(restoring)),
    );
    _link = restoring;
  }

  /// Un essai : relit ce que l'essai précédent a posé, sinon (re)pose les
  /// cibles et le mode voulu par l'état courant.
  Future<void> _restore(LinkRestoring restoring) async {
    final attempt = restoring.attempt;
    bool stale() => _life is ServiceDisposed || !identical(_link, restoring);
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
        if (_settings.profileLoaded &&
            modeOk &&
            (targets == null || _hasTargets(targets))) {
          _settings.mode = mode;
          if (targets != null) _settings.targets = _targetDevices;
          _link = LinkConnected();
          _log.info('InputPlumber controller restored, intercept mode $mode');
          return;
        }
      }
      if (attempt < retryDelays.length) {
        final targets = await _source.readTargetDevices();
        if (stale()) return;
        // `SetTargetDevices` recrée les manettes : seulement si nécessaire.
        if (targets == null || !_hasTargets(targets)) {
          await _writeTargets();
          if (stale()) return;
        } else {
          _settings.targets = _targetDevices;
        }
        if (!_settings.profileLoaded) {
          var base = _baseProfile;
          if (base is! BaseProfileRead) {
            base = BaseProfileRead(await _source.readProfileYaml());
            if (stale()) return;
            _baseProfile = base;
          }
          await _source.loadProfileFromYaml(_patched(base));
          if (stale()) return;
          _settings
            ..profileLoaded = true
            ..activationSet = false;
        }
        _settings.mode = null;
        await _applyMode();
      }
    } on Object catch (e) {
      _log.fine('InputPlumber restore attempt $attempt failed: $e');
    }
    if (stale()) return;
    if (attempt < retryDelays.length) {
      _scheduleRestore(retryDelays[attempt], attempt + 1);
    } else {
      _link = LinkAbandoned();
      _log.warning('InputPlumber controller not restored, giving up');
      _errors.report('InputPlumber: the controller could not be restored');
    }
  }

  bool _hasTargets(List<String> types) =>
      types.length == _targetDevices.length &&
      types.toSet().containsAll(_targetDevices);

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // --- Mode d'interception ---------------------------------------------------

  int get _wantedMode => _appForeground && !_isolation.interceptsAll
      ? InterceptMode.pass
      : InterceptMode.always;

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
    if (_life is ServiceDisposed && _initialMode == null) return;
    if (seq != _modeRequestSeq) return;
    final mode = _wantedMode;
    // Une coupure pendant l'écriture remplace `_settings` : ce qui est noté
    // ici ne compte alors plus.
    final settings = _settings;
    try {
      if (mode == InterceptMode.pass && !settings.activationSet) {
        await _source.setInterceptActivation(passActivation);
        settings.activationSet = true;
      }
      if (seq != _modeRequestSeq) return;
      if (_settings.mode != mode) {
        await _source.setInterceptMode(mode);
        _log.info(
          'InputPlumber intercept mode ${_settings.mode ?? _initialMode} '
          '-> $mode (foreground=$_appForeground, '
          'isolated=${_isolation.interceptsAll})',
        );
      }
      settings.mode = mode;
    } on Object catch (e) {
      settings.mode = null;
      if (!_link.recovering) {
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
    if (_life is ServiceDisposed || _link is! LinkConnected) return;
    _reconcileTimer?.cancel();
    final settings = _settings..mode = null;
    final applied = _applyMode();
    final seq = _modeRequestSeq;
    bool stale() =>
        _life is ServiceDisposed ||
        !identical(settings, _settings) ||
        seq != _modeRequestSeq;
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
    if (_life is! ServiceRunning || _appForeground == foreground) return;
    _appForeground = foreground;
    try {
      await _applyMode();
    } on Object catch (e) {
      // Pendant une coupure, le retour repose cet état.
      if (!_link.recovering) _errors.report('InputPlumber: $e');
      _reconcileMode();
    }
  }

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (_life is! ServiceRunning) return _notStarted();
    final acquiring = IsolationAcquiring();
    _isolation = acquiring;
    _log.info('InputPlumber isolation: acquiring');
    try {
      await _applyMode().timeout(timeout);
    } on Object catch (e) {
      _settleIsolation(acquiring, const IsolationFailed());
      _reconcileMode();
      return _fail(e);
    }
    _generation++;
    _log.info('InputPlumber isolation acquired (generation $_generation)');
    _settleIsolation(acquiring, const IsolationAcquired());
    _emit(InputIsolationState.acquired);
    return InputIsolationResult(
      code: InputIsolationResultCode.acquired,
      state: InputIsolationState.acquired,
      generation: _generation,
    );
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    if (_life is! ServiceRunning) return _notStarted();
    if (generation != null && generation != _generation) {
      return InputIsolationResult(
        code: InputIsolationResultCode.staleGeneration,
        state: _isolation.published,
        generation: _generation,
      );
    }
    final releasing = IsolationReleasing(_isolation);
    _isolation = releasing;
    try {
      await _applyMode().timeout(timeout);
    } on Object catch (e) {
      // La libération n'a pas eu lieu.
      _settleIsolation(releasing, releasing.previous);
      _reconcileMode();
      return _fail(e);
    }
    _log.info('InputPlumber isolation released (generation $_generation)');
    _settleIsolation(releasing, const IsolationReleased());
    _emit(InputIsolationState.released);
    return InputIsolationResult(
      code: InputIsolationResultCode.released,
      state: InputIsolationState.released,
      generation: _generation,
    );
  }

  /// Remplace la demande terminée [request] par son issue, qu'elle soit
  /// courante ou sous des libérations en cours. Dépassée par une acquisition
  /// plus récente, elle ne change rien.
  void _settleIsolation(Isolation request, Isolation outcome) {
    if (identical(_isolation, request)) {
      _isolation = outcome;
      return;
    }
    var above = _isolation;
    while (above is IsolationReleasing) {
      if (identical(above.previous, request)) {
        above.previous = outcome;
        return;
      }
      above = above.previous;
    }
  }

  InputIsolationResult _notStarted() => const InputIsolationResult(
        code: InputIsolationResultCode.notStarted,
        state: InputIsolationState.failed,
        generation: 0,
        message: 'InputPlumber input service is not active.',
      );

  InputIsolationResult _fail(Object error) {
    final code = error is TimeoutException
        ? InputIsolationResultCode.timeout
        : InputIsolationResultCode.failed;
    final message = '$error';
    _log.warning('InputPlumber isolation failed (${code.name}): $message');
    _emit(InputIsolationState.failed, message: message);
    return InputIsolationResult(
      code: code,
      state: InputIsolationState.failed,
      generation: _generation,
      message: message,
    );
  }

  void _emit(InputIsolationState state, {String? message}) {
    if (_isolationEvents.isClosed) return;
    _isolationEvents.add(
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

  /// Forces a full refresh of the composite device and re-applies the active
  /// virtual targets, launcher profile and intercept mode without duplicating
  /// D-Bus subscriptions. Safe and idempotent when called repeatedly or when
  /// the service is not running.
  Future<void> reset() {
    if (_life is! ServiceRunning) return Future<void>.value();
    final inFlight = _resetInFlight;
    if (inFlight != null) return inFlight;
    final run = _performReset();
    _resetInFlight = run;
    return run.whenComplete(() {
      if (identical(_resetInFlight, run)) {
        _resetInFlight = null;
      }
    });
  }

  Future<void> _performReset() async {
    if (_life is! ServiceRunning) return;
    if (_link case LinkRestoring(:final timer)) timer.cancel();
    _reconcileTimer?.cancel();
    _link = LinkConnected();
    _settings = ServiceSettings();
    _releaseHeld();

    final settings = _settings;
    try {
      await _source.refresh();
      if (_life is! ServiceRunning || !identical(settings, _settings)) return;

      final name = await _safeName();
      if (_life is! ServiceRunning || !identical(settings, _settings)) return;
      if (name != null) {
        _currentDevices = List.unmodifiable([
          InputDeviceInfo(
            eventPath: 'inputplumber:CompositeDevice0',
            name: name,
            isGamepad: true,
            origin: InputDeviceOrigin.builtin,
            virtualTarget: currentTargetGamepad,
          ),
        ]);
        if (!_devices.isClosed) _devices.add(_currentDevices);
      }

      await _writeTargets();
      if (_life is! ServiceRunning || !identical(settings, _settings)) return;

      var base = _baseProfile;
      if (base is! BaseProfileRead) {
        base = BaseProfileRead(await _source.readProfileYaml());
        if (_life is! ServiceRunning || !identical(settings, _settings)) return;
        _baseProfile = base;
      }
      await _source.loadProfileFromYaml(_patched(base));
      if (_life is! ServiceRunning || !identical(settings, _settings)) return;
      settings
        ..profileLoaded = true
        ..activationSet = false;

      await _applyMode();
      _log.info('InputPlumber controller reset, intercept mode $_wantedMode');
    } on Object catch (e) {
      _log.warning('InputPlumber reset failed', e);
      _errors.report('InputPlumber: $e');
      if (_life is ServiceRunning && identical(settings, _settings)) {
        _reconcileMode();
      }
      rethrow;
    }
  }

  @override
  Future<void> dispose() {
    if (_life case ServiceDisposed(:final done)) return done;
    final done = _dispose();
    _life = ServiceDisposed(done);
    return done;
  }

  Future<void> _dispose() async {
    final restore = _initialMode;
    final restoreProfile = _initialProfilePath;
    if (_link case LinkRestoring(:final timer)) timer.cancel();
    _reconcileTimer?.cancel();
    await _linkSub?.cancel();
    await _sub?.cancel();
    await _passiveSub?.cancel();
    await _passive?.close();
    await _modeQueue.catchError((Object _) {});
    if (restoreProfile != null) {
      try {
        await _source.loadProfilePath(restoreProfile);
      } on Object {
        // Le service est peut-être déjà parti : rien à restaurer.
      }
    }
    if (restore != null) {
      try {
        await _source.setInterceptMode(restore);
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
      _isolationEvents.close(),
    ]);
  }
}
