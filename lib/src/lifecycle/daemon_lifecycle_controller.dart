// Layer 4 — DaemonLifecycleController: IPC adapter implementing
// [LifecycleControllerPort] on top of [DaemonClient] (`switch-launcherd`).
//
// Keeps no process instance locally (`active` is always `null`); the daemon
// owns the OS process, cgroups, compositor tracking and input isolation. All
// getters reflect the latest [LifecycleSnapshot] received from `hello` or
// `snapshot` events.

import 'dart:async';

import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_options.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class DaemonLifecycleController implements LifecycleControllerPort {
  DaemonLifecycleController({
    required DaemonClient client,
    this.clientName = 'switch_launcher',
    this.clientVersion,
  }) : _client = client {
    _eventsSub = _client.events.listen(_handleEvent);
    _connectionSub = _client.connectionStates.listen(_handleConnectionState);
  }

  final DaemonClient _client;
  final String clientName;
  final String? clientVersion;

  final _events = LifecycleEvents();

  StreamSubscription<DaemonEvent>? _eventsSub;
  StreamSubscription<DaemonConnectionState>? _connectionSub;

  LifecycleSnapshot _snapshot = const LifecycleSnapshot(
    state: LifecycleState.stopped,
    applicationId: '',
    title: '',
  );
  bool _quickMenuOpen = false;
  bool _connecting = false;
  bool _hasSyncedOnce = false;
  bool _disposed = false;

  @override
  AppInstance? get active => null;

  @override
  GuideSessionState get guideState => _snapshot.guideState;

  @override
  bool get guideIsOpen => guideState == GuideSessionState.open;

  @override
  bool get guideSessionActive =>
      guideState == GuideSessionState.open ||
      guideState == GuideSessionState.retained;

  @override
  bool get quickMenuOpen => _quickMenuOpen;

  @override
  bool get inputIsolationHeld =>
      _snapshot.inputIsolationState == InputIsolationState.acquired;

  @override
  bool get hasActive => _snapshot.state.isActive;

  @override
  bool get hasPendingLaunch =>
      _snapshot.state == LifecycleState.stopped && _snapshot.launching;

  @override
  LifecycleState get state => _snapshot.state;

  @override
  LifecycleSnapshot get snapshot => _snapshot;

  @override
  Stream<LifecycleState> get onState => _events.states;

  @override
  Stream<ControllerSignal> get onSignal => _events.signals;

  @override
  Stream<LifecycleError> get onError => _events.errors;

  /// Connects the underlying [DaemonClient] (if needed), negotiates v1 via
  /// `hello`, and synchronizes the initial [LifecycleSnapshot].
  ///
  /// Rethrows on transport or handshake failure so the caller can degrade or
  /// fall back to the local in-process controller.
  Future<void> connect() async {
    if (_disposed) {
      throw const DaemonException(
        DaemonErrorDto(
          code: DaemonErrorCodes.disposed,
          message: 'DaemonLifecycleController has been disposed',
        ),
      );
    }
    _connecting = true;
    try {
      await _client.connect();
      await _syncHello();
      _hasSyncedOnce = true;
    } finally {
      _connecting = false;
    }
  }

  /// Delegates a volume, brightness, battery, or toast OSD to the daemon.
  Future<void> showOsd(DaemonOsdRequest request) =>
      _sendVoid(DaemonCommand.showOsd(request), context: 'showOsd');

  @override
  void updateOptions(LifecycleOptions next) {
    unawaited(
      _sendVoid(
        DaemonCommand(
          DaemonCommands.updateOptions,
          params: <String, Object?>{
            'launchTimeoutMs': next.launchTimeout.inMilliseconds,
            'closeTimeoutMs': next.closeTimeout.inMilliseconds,
            'isolationTimeoutMs': next.isolationTimeout.inMilliseconds,
            'steamWindowTimeoutMs': next.steamWindowTimeout.inMilliseconds,
          },
        ),
        context: 'updateOptions',
      ),
    );
  }

  @override
  Future<void> launch(CatalogApplication entry) => _sendVoid(
    DaemonCommand(
      DaemonCommands.launch,
      params: <String, Object?>{
        'id': entry.id,
        'title': entry.title,
        'spec': _specToJson(entry.launchSpec),
      },
    ),
    context: 'launch',
    errorKind: LifecycleErrorKind.launchFailed,
    errorTitle: entry.title,
  );

  @override
  void cancelPendingLaunch() {
    unawaited(
      _sendVoid(
        DaemonCommand(DaemonCommands.cancelPendingLaunch),
        context: 'cancelPendingLaunch',
      ),
    );
  }

  @override
  Future<void> handleGuide() => _sendVoid(
    DaemonCommand(DaemonCommands.guide),
    context: 'guide',
    errorKind: LifecycleErrorKind.guideUnavailable,
    errorTitle: _snapshot.title,
  );

  @override
  Future<void> openGuideMenu() => _sendVoid(
    DaemonCommand(DaemonCommands.openGuideMenu),
    context: 'openGuideMenu',
    errorKind: LifecycleErrorKind.guideUnavailable,
    errorTitle: _snapshot.title,
  );

  @override
  Future<void> retainSessionAtLauncher() => _sendVoid(
    DaemonCommand(DaemonCommands.retainAtLauncher),
    context: 'retainAtLauncher',
    errorKind: LifecycleErrorKind.retainFailed,
    errorTitle: _snapshot.title,
  );

  @override
  Future<bool> openQuickMenu() async {
    if (_disposed) return false;
    try {
      final result = await _client.send(
        DaemonCommand(DaemonCommands.openQuickMenu),
      );
      final opened = result['opened'];
      return opened is bool ? opened : true;
    } on Object catch (error) {
      _events.error(
        LifecycleErrorKind.quickMenuUnavailable,
        error,
        title: _snapshot.title,
      );
      return false;
    }
  }

  @override
  Future<void> closeQuickMenu() => _sendVoid(
    DaemonCommand(DaemonCommands.closeQuickMenu),
    context: 'closeQuickMenu',
    errorKind: LifecycleErrorKind.quickMenuStuck,
    errorTitle: _snapshot.title,
  );

  /// In protocol v1, pausing is performed via `openGuideMenu`.
  @override
  Future<void> pause() => _sendVoid(
    DaemonCommand(DaemonCommands.openGuideMenu),
    context: 'pause',
    errorKind: LifecycleErrorKind.pauseFailed,
    errorTitle: _snapshot.title,
  );

  /// In protocol v1, resuming is performed via `returnToSession`.
  @override
  Future<void> resume() => _sendVoid(
    DaemonCommand(DaemonCommands.returnToSession),
    context: 'resume',
    errorKind: LifecycleErrorKind.returnFailed,
    errorTitle: _snapshot.title,
  );

  @override
  Future<void> returnToSession() => _sendVoid(
    DaemonCommand(DaemonCommands.returnToSession),
    context: 'returnToSession',
    errorKind: LifecycleErrorKind.returnFailed,
    errorTitle: _snapshot.title,
  );

  @override
  Future<void> closeActive() => _sendVoid(
    DaemonCommand(DaemonCommands.closeActive),
    context: 'closeActive',
    errorKind: LifecycleErrorKind.closeFailed,
    errorTitle: _snapshot.title,
  );

  @override
  Future<void> wakeDisplay() => _sendVoid(
    DaemonCommand(DaemonCommands.wakeDisplay),
    context: 'wakeDisplay',
    errorKind: LifecycleErrorKind.displayFailed,
  );

  @override
  Future<void> presentLauncher({
    Duration timeout = const Duration(seconds: 15),
    Duration retryEvery = const Duration(milliseconds: 250),
  }) => _sendVoid(
    DaemonCommand(DaemonCommands.presentLauncher),
    timeout: timeout,
    context: 'presentLauncher',
    errorKind: LifecycleErrorKind.homeUnavailable,
  );

  /// Orphan recovery is owned by `switch-launcherd`; `hello` already reports
  /// the live session state.
  @override
  Future<void> recoverOrphans() => Future<void>.value();

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _eventsSub?.cancel();
    _eventsSub = null;
    await _connectionSub?.cancel();
    _connectionSub = null;
    await _client.dispose();
    await _events.close();
  }

  Future<void> _syncHello() async {
    final result = await _client.sendHello(
      clientName: clientName,
      clientVersion: clientVersion,
    );
    final rawSnapshot = result['snapshot'];
    if (rawSnapshot is Map<Object?, Object?>) {
      final map = _stringKeyMap(rawSnapshot);
      if (map != null) {
        _applySnapshotJson(map);
      } else {
        Log.lifecycle.warning('daemon hello snapshot has non-string keys');
      }
    }
  }

  Future<void> _syncHelloSafe() async {
    if (_disposed) return;
    try {
      await _syncHello();
    } on Object catch (error) {
      Log.lifecycle.warning('daemon hello resync failed', error);
    }
  }

  void _handleConnectionState(DaemonConnectionState next) {
    if (_disposed || _connecting || !_hasSyncedOnce) return;
    if (next == DaemonConnectionState.connected) {
      unawaited(_syncHelloSafe());
    }
  }

  Future<void> _sendVoid(
    DaemonCommand command, {
    required String context,
    Duration? timeout,
    LifecycleErrorKind? errorKind,
    String errorTitle = '',
  }) async {
    if (_disposed) return;
    try {
      await _client.send(command, timeout: timeout);
    } on Object catch (error) {
      if (errorKind != null) {
        _events.error(errorKind, error, title: errorTitle);
      } else {
        Log.lifecycle.warning('daemon $context failed', error);
      }
    }
  }

  void _handleEvent(DaemonEvent event) {
    if (_disposed) return;
    switch (event.event) {
      case DaemonEvents.snapshot:
        _applySnapshotJson(event.data);
      case DaemonEvents.signal:
        _handleSignalEvent(event.data);
      case DaemonEvents.error:
        _handleErrorEvent(event.data);
      case DaemonEvents.nav:
      case DaemonEvents.guidePressed:
      case DaemonEvents.quickMenuPressed:
      case DaemonEvents.activity:
        // Handled outside LifecycleControllerPort when routed by the daemon.
        break;
      default:
        Log.lifecycle.fine('ignoring unknown daemon event: ${event.event}');
    }
  }

  void _applySnapshotJson(Map<String, Object?> data) {
    final DaemonSnapshotDto dto;
    try {
      dto = DaemonSnapshotDto.fromJson(data);
    } on FormatException catch (error) {
      Log.lifecycle.warning('malformed daemon snapshot event: $error');
      return;
    }

    final parsedState = _parseEnum(LifecycleState.values, dto.state);
    final parsedGuide = _parseEnum(GuideSessionState.values, dto.guideState);
    final parsedIsolation = _parseEnum(
      InputIsolationState.values,
      dto.inputIsolationState,
    );
    if (parsedState == null || parsedGuide == null || parsedIsolation == null) {
      Log.lifecycle.warning(
        'ignoring daemon snapshot with unknown enum value: ${dto.toJson()}',
      );
      return;
    }

    final next = LifecycleSnapshot(
      state: parsedState,
      applicationId: dto.applicationId,
      title: dto.title,
      guideState: parsedGuide,
      inputIsolationState: parsedIsolation,
      inputIsolationGeneration: dto.inputIsolationGeneration,
      launching: dto.launching,
      applicationInFront: dto.applicationInFront,
    );
    final changed = next != _snapshot || dto.quickMenuOpen != _quickMenuOpen;
    _snapshot = next;
    _quickMenuOpen = dto.quickMenuOpen;
    if (changed) {
      _events.state(_snapshot.state);
    }
  }

  void _handleSignalEvent(Map<String, Object?> data) {
    final raw = data['signal'];
    if (raw is! String) {
      Log.lifecycle.warning('malformed daemon signal event: $data');
      return;
    }
    final signal = _parseEnum(ControllerSignal.values, raw);
    if (signal == null) {
      Log.lifecycle.warning('unknown daemon signal: $raw');
      return;
    }
    _events.signal(signal);
  }

  void _handleErrorEvent(Map<String, Object?> data) {
    final rawKind = data['kind'];
    if (rawKind is! String) {
      Log.lifecycle.warning('malformed daemon error event: $data');
      return;
    }
    final kind = _parseEnum(LifecycleErrorKind.values, rawKind);
    if (kind == null) {
      Log.lifecycle.warning('unknown daemon error kind: $rawKind');
      return;
    }
    final title = data['title'] is String ? data['title']! as String : '';
    final detail = data['detail'] is String ? data['detail']! as String : '';
    _events.error(kind, detail, title: title);
  }
}

Map<String, Object?> _specToJson(ApplicationLaunchSpec spec) =>
    <String, Object?>{
      'executable': spec.executable,
      'arguments': spec.arguments,
      'cwd': spec.cwd,
      'fullscreen': spec.fullscreen,
      'profile': spec.profile.name,
      'guideAction': spec.guideAction.name,
      'steamAppId': spec.steamAppId,
      'environment': spec.environment,
      'processTree': spec.processTree,
      'wrapper': spec.wrapper,
    };

T? _parseEnum<T extends Enum>(List<T> values, String name) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

Map<String, Object?>? _stringKeyMap(Map<Object?, Object?> raw) {
  final out = <String, Object?>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    if (key is! String) return null;
    out[key] = entry.value;
  }
  return out;
}
