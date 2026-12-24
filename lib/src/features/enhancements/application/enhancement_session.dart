// Puts the enhancements into a game as it starts, and passes later changes on
// while it runs. Best effort: a system that fails is reported and left out,
// the game starts anyway.

import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class EnhancementSession {
  EnhancementSession({
    required List<EnhancementPort> ports,
    required Future<EnhancementValues> Function(String appId) values,
    required void Function(Enhancement system, EnhancementException error)
    onFailed,
  }) : _ports = ports,
       _values = values,
       _onFailed = onFailed;

  final List<EnhancementPort> _ports;
  final Future<EnhancementValues> Function(String appId) _values;
  final void Function(Enhancement system, EnhancementException error) _onFailed;

  String? _appId;
  CatalogApplication? _application;
  List<EnhancementPort> _loaded = const [];
  Future<void> _tail = Future.value();

  /// [system] was put into the game [appId] when it last started.
  bool isLoaded(Enhancement system, String appId) =>
      _appId == appId && _loaded.any((port) => port.system == system);

  /// Why [option] cannot act on the game [appId], started last; null when it
  /// can, or could at its next start.
  Future<String?> obstacle(
    EnhancementOption option,
    String appId,
    EnhancementValues values,
  ) async {
    final application = _application;
    if (application == null || _appId != appId) return null;
    return obstacleForApplication(option, application, values);
  }

  /// Why [option] cannot act on [application], whether running or not.
  Future<String?> obstacleForApplication(
    EnhancementOption option,
    CatalogApplication application,
    EnhancementValues values,
  ) async {
    final system = enhancementOf(option);
    final port = _ports.where((port) => port.system == system).firstOrNull;
    if (port == null) return null;
    // A switch is judged by what turning it on would do.
    return _obstacle(
      port,
      application,
      option.isToggle ? values.under({option.key: 'on'}) : values,
    );
  }

  static Future<String?> _obstacle(
    EnhancementPort port,
    CatalogApplication application,
    EnhancementValues values,
  ) async => switch (application.source.kind) {
    // Mostly desktop software.
    CatalogSourceKind.desktop ||
    CatalogSourceKind.other => 'Not for this application',
    CatalogSourceKind.local ||
    CatalogSourceKind.steam ||
    CatalogSourceKind.emulation ||
    CatalogSourceKind.flatpak => port.obstacle(application.launchSpec, values),
  };

  /// [application] as it should be started.
  Future<CatalogApplication> prepare(CatalogApplication application) async {
    _appId = application.id;
    _application = application;
    _loaded = const [];
    final values = await _values(application.id);
    var spec = application.launchSpec;
    final loaded = <EnhancementPort>[];
    for (final port in _ports) {
      if (await port.status() != EnhancementStatus.detected) continue;
      if (await _obstacle(port, application, values) case final reason?) {
        Log.perf.info('${port.system.id} not for "${application.id}": $reason');
        continue;
      }
      try {
        final next = await port.prepare(spec, values);
        final changedSpec = next != spec;
        spec = next;
        // Track ports that changed the launch spec, or non-live ports that
        // passed obstacle() and prepared the game on disk (like OptiScaler
        // editing OptiScaler.ini). Live-capable ports that left spec untouched
        // (e.g. MAKO turned off) stay out of _loaded so a later refresh()
        // never writes to a game started without them.
        if (changedSpec || !port.system.options.any((o) => o.live)) {
          loaded.add(port);
        }
      } on EnhancementException catch (e) {
        Log.perf.warning('${port.system.id} left out', e);
        _onFailed(port.system, e);
      }
    }
    if (loaded.isEmpty) return application;
    _loaded = loaded;
    Log.perf.info(
      'enhancements in "${application.id}": '
      '${loaded.map((port) => port.system.id).join(', ')}',
    );
    return spec == application.launchSpec
        ? application
        : _Prepared(application, spec);
  }

  /// The store that started the game left the enhancements out.
  void leftOut(StoreOptionsIssue issue) {
    final loaded = _loaded;
    _loaded = const [];
    if (loaded.isEmpty) return;
    _onFailed(
      loaded.first.system,
      EnhancementException(switch (issue) {
        StoreOptionsIssue.storeRunning =>
          'Steam is open: close it, then start the game again',
        StoreOptionsIssue.tooComplex =>
          'The launch options of this game are too complex, left as they are',
        StoreOptionsIssue.unavailable =>
          'The launch options of this game could not be written',
        StoreOptionsIssue.ignored => 'Steam did not keep the launch option',
      }),
    );
  }

  /// Passes the current choices to the game that runs, in the order they were
  /// made. Throws [EnhancementException].
  Future<void> refresh() {
    final run = _tail.then((_) async {
      final appId = _appId;
      if (appId == null || _loaded.isEmpty) return;
      final values = await _values(appId);
      for (final port in _loaded) {
        await port.update(values);
      }
    });
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }
}

/// The same application, started another way.
class _Prepared implements CatalogApplication {
  const _Prepared(this._application, this.launchSpec);

  final CatalogApplication _application;

  @override
  final ApplicationLaunchSpec launchSpec;
  @override
  String get id => _application.id;
  @override
  String get title => _application.title;
  @override
  String? get subtitle => _application.subtitle;
  @override
  String? get badge => _application.badge;
  @override
  Uri? get artwork => _application.artwork;
  @override
  CatalogSource get source => _application.source;
}

/// Starts applications through [prepare]; everything else is [_port]'s.
class EnhancedProcess implements ProcessPort {
  const EnhancedProcess(this._port, this._prepare, {this.onStoreIssue});

  final ProcessPort _port;
  final void Function(StoreOptionsIssue issue)? onStoreIssue;
  final Future<CatalogApplication> Function(CatalogApplication application)
  _prepare;

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    final launch = await _port.launch(
      await _prepare(application),
      isCancelled: isCancelled,
    );
    if (launch.storeIssue case final issue?) onStoreIssue?.call(issue);
    return launch;
  }

  @override
  bool pause(ProcessScope scope) => _port.pause(scope);
  @override
  bool resume(ProcessScope scope) => _port.resume(scope);
  @override
  bool isAlive(ProcessScope scope) => _port.isAlive(scope);
  @override
  Future<void> exited(ProcessScope scope) => _port.exited(scope);
  @override
  Set<int> windowPids(ProcessScope scope) => _port.windowPids(scope);
  @override
  Future<void> terminate(ProcessScope scope, Duration timeout) =>
      _port.terminate(scope, timeout);
  @override
  bool matches(ProcessIdentity identity) => _port.matches(identity);
  @override
  Future<void> dispose() => _port.dispose();
}
