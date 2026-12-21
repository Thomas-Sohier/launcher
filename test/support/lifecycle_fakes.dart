// Inert lifecycle ports, for tests that need an `AppController` but no
// compositor, process or file.

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

class NoopCompositor implements CompositorPort {
  @override
  Stream<CompositorWindowEvent> get onWindow => const Stream.empty();

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async => null;

  @override
  Future<void> presentApplication(
    int windowId, {
    required bool fullscreen,
  }) async {}

  @override
  Future<void> adoptApplicationWindow(int windowId) async {}

  @override
  Future<void> showApplication(int? windowId) async {}

  @override
  Future<void> showLauncher() async {}

  @override
  Future<void> wakeDisplay() async {}

  @override
  Future<void> close() async {}
}

/// Refuses to start or signal anything.
class NoProcessPort implements ProcessPort {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}: no process in tests');
}

class MemoryPausedSessionStore implements PausedSessionStore {
  ProcessIdentity? session;

  @override
  Future<ProcessIdentity?> read() async => session;

  @override
  Future<void> write(ProcessIdentity session) async => this.session = session;

  @override
  Future<void> clear() async => session = null;
}

/// An application paused behind the launcher.
AppInstance pausedInstance(CatalogApplication entry) => AppInstance(
  entry: entry,
  launch: ProcessLaunch(
    process: _NoProcess(),
    scope: const ProcessScope.group(4242),
  ),
  state: LifecycleState.paused,
);

class _NoProcess implements ProcessHandle {
  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => Future<int>.value(0);
}
