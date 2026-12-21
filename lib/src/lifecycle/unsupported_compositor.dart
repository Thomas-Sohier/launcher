import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';

/// Repli quand aucun compositeur supporté n'est joignable : l'accueil reste
/// navigable, toute intention d'affichage échoue proprement.
class UnsupportedCompositor implements CompositorPort {
  const UnsupportedCompositor([this.reason = 'no supported compositor found']);

  final String reason;

  @override
  Stream<CompositorWindowEvent> get onWindow => const Stream.empty();

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async => null;

  @override
  Future<void> presentApplication(int windowId, {required bool fullscreen}) =>
      _fail();

  @override
  Future<void> adoptApplicationWindow(int windowId) => _fail();

  @override
  Future<void> showApplication(int? windowId) => _fail();

  @override
  Future<void> showLauncher() => _fail();

  @override
  Future<void> wakeDisplay() async {}

  @override
  Future<void> close() async {}

  Future<void> _fail() => Future.error(CompositorException(reason));
}
